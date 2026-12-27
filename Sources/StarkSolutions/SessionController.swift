import AppKit
import AVFoundation
import Combine
import QuartzCore
import StarkCore

@MainActor
protocol EventOutput: AnyObject {
    var isAuthorized: Bool { get }
    func requestAccess()
    func send(_ command: Command) -> Bool
    func releaseDrag()
}

@MainActor
protocol StopShortcut: AnyObject {
    func install(_ action: @escaping () -> Void) -> Bool
    func uninstall()
}

extension MacEventDriver: EventOutput {}
extension EmergencyStop: StopShortcut {}

/// Only the viewfinder subscribes to full-rate camera frames.
@MainActor
final class Viewfinder: ObservableObject {
    @Published var frame: CameraFrame?
}

@MainActor
final class SessionController: ObservableObject {
    enum Mode { case off, starting, preview, controlling }
    enum Tracking { case empty, incomplete, single, multiple }
    enum PrivacyPane: String { case camera = "Camera", accessibility = "Accessibility" }

    @Published private(set) var mode = Mode.off
    @Published private(set) var tracking = Tracking.empty
    @Published private(set) var gesture = Gesture.idle
    @Published private(set) var profile: PerformanceProfile
    @Published private(set) var allowHiddenControl: Bool
    @Published private(set) var limit: EnergyLimit
    @Published private(set) var plan: CapturePlan = .off
    @Published private(set) var visibility: WindowVisibility = .front
    @Published private(set) var metrics: RuntimeMetrics?
    @Published private(set) var waitingForHand = false
    @Published private(set) var notice: String?
    @Published private(set) var settings: PrivacyPane?
    @Published private(set) var feedback: String?
    let viewfinder = Viewfinder()
    @Published private(set) var testingCamera = false
    @Published private(set) var lastCheck: CameraCheck.Report?
    private var diagnostic = CameraCheck()

    private let camera = CameraPipeline()
    private let driver: EventOutput
    private let shortcut: StopShortcut
    private var engine = GestureEngine()
    private var clock: Timer?
    private var generation = 0
    private var lastFrame: TimeInterval = 0
    private var lastHand: TimeInterval = 0
    private var ignoreUntil: TimeInterval = 0
    private var feedbackUntil: TimeInterval = 0
    private var meter = FrameMeter()
    private var processSample: ProcessSample?
    private let preferences: UserDefaults?

    init(driver: EventOutput, shortcut: StopShortcut,
         preferences: UserDefaults? = nil, limit: EnergyLimit = .normal) {
        self.driver = driver
        self.shortcut = shortcut
        self.preferences = preferences
        self.limit = limit
        profile = PerformanceProfile(rawValue: preferences?.string(forKey: "profile") ?? "") ?? .balanced
        allowHiddenControl = preferences?.object(forKey: "allowHiddenControl") as? Bool ?? true
    }

    func selectProfile(_ value: PerformanceProfile) {
        guard profile != value else { return }
        profile = value
        preferences?.set(value.rawValue, forKey: "profile")
        configureBudget()
    }

    func setHiddenControl(_ value: Bool) {
        guard allowHiddenControl != value else { return }
        allowHiddenControl = value
        preferences?.set(value, forKey: "allowHiddenControl")
        configureBudget()
    }

    func setVisibility(_ value: WindowVisibility) {
        guard visibility != value else { return }
        visibility = value
        if value == .hidden { viewfinder.frame = nil }
        configureBudget()
    }

    func updateEnergy(_ value: EnergyLimit) {
        guard limit != value else { return }
        limit = value
        configureBudget()
    }

    private func configureBudget() {
        guard mode != .off else { return }
        let next = CapturePlan.resolve(
            profile: profile, visibility: visibility, controlling: controlling,
            allowHiddenControl: allowHiddenControl, waitingForHand: waitingForHand, limit: limit
        )
        guard next != .off else {
            stop(limit == .critical
                 ? "La temperatura de la Mac es muy alta. Espera a que se enfríe."
                 : "Se apagó la cámara al ocultar la ventana. Pulsa Iniciar cámara para volver.")
            return
        }
        guard plan != next else { return }
        plan = next
        camera.update(next)
        metrics = nil
        meter = FrameMeter()
        processSample = nil
    }

    var controlling: Bool { mode == .controlling }
    var running: Bool { mode == .preview || controlling }

    /// Optional, time-limited preview for checking hardware. Only aggregate counts
    /// go to the invoking terminal. No images or landmarks are exported.
    func runCameraCheck() {
        guard mode == .off else { return }
        diagnostic = CameraCheck()
        testingCamera = true
        start()
        let run = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            guard let self, self.generation == run, self.testingCamera else { return }
            self.stop("Prueba cancelada por tiempo de espera.")
        }
    }

    func start() {
        guard mode == .off else { return }
        // Never attach the previous run's measurements to a rejected start.
        lastCheck = nil
        guard visibility != .hidden, limit != .critical else {
            stop("Abre la ventana y comprueba que la temperatura de la Mac permita iniciar la cámara.")
            return
        }
        settings = nil
        notice = nil
        guard CameraPipeline.hasBuiltInCamera else {
            stop("No se encontró la cámara integrada. Abre la tapa de la MacBook y vuelve a intentarlo.")
            return
        }
        generation += 1
        let run = generation
        mode = .starting
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: beginCapture(run)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
                Task { @MainActor in
                    guard let self, self.generation == run else { return }
                    if allowed { self.beginCapture(run) } else { self.cameraDenied() }
                }
            }
        default: cameraDenied()
        }
    }

    private func cameraDenied() {
        stop("Autoriza la cámara para Stark Solutions en Privacidad y seguridad.")
        settings = .camera
    }

    func dismissNotice() {
        settings = nil
        notice = nil
    }

    func showSettings() {
        guard let settings,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(settings.rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func beginCapture(_ run: Int) {
        startPreview(at: CACurrentMediaTime())
        guard mode == .starting, generation == run else { return }
        scheduleWatchdog()
        camera.start(plan: plan, onFrame: { [weak self] frame in
            guard let self, self.generation == run else { return }
            self.receive(frame, now: CACurrentMediaTime())
        }, onError: { [weak self] message in
            guard let self, self.generation == run else { return }
            self.stop(message)
        })
    }

    private func scheduleWatchdog() {
        clock?.invalidate()
        let timer = Timer(timeInterval: controlling ? 0.10 : 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(at: CACurrentMediaTime()) }
        }
        timer.tolerance = controlling ? 0.005 : 0.05
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    func startPreview(at now: TimeInterval) {
        lastFrame = now
        lastHand = now
        mode = .starting
        configureBudget()
    }

    func toggleControl(now: TimeInterval = CACurrentMediaTime()) {
        if controlling { pause(); return }
        guard !testingCamera, mode == .preview, visibility != .hidden, tracking != .multiple else { return }
        guard (0...0.30).contains(now - lastFrame) else {
            notice = "Espera a recibir video reciente antes de activar el control."
            return
        }
        guard driver.isAuthorized else {
            settings = .accessibility
            notice = "Permite el acceso en Accesibilidad y vuelve a pulsar Activar control."
            driver.requestAccess()
            return
        }
        settings = nil
        guard shortcut.install({ [weak self] in self?.stop("Sesión detenida con ⌃⌥Esc.") }) else {
            notice = "El atajo ⌃⌥Esc está ocupado. Libéralo antes de activar el control."
            return
        }
        resetGesture()
        notice = nil
        lastHand = now
        ignoreUntil = now + 0.60
        mode = .controlling
        waitingForHand = false
        configureBudget()
        if clock != nil { scheduleWatchdog() }
    }

    func pause(_ reason: String? = nil) {
        if visibility == .hidden {
            stop(reason ?? "Control pausado y cámara apagada.")
            return
        }
        shortcut.uninstall()
        resetGesture()
        if controlling { mode = .preview }
        notice = reason
        settings = nil
        configureBudget()
        if clock != nil { scheduleWatchdog() }
    }

    private func resetGesture() {
        driver.releaseDrag()
        _ = engine.reset()
        gesture = .idle
        feedback = nil
    }

    func stop(_ reason: String? = nil) {
        if testingCamera {
            testingCamera = false
            var result = (reason ?? "Prueba cancelada.") + "\n"
            if let report = lastCheck {
                let m = report.metrics
                result += "\(m.frames.framesPerSecond) fps · mediana \(m.frames.latencyMS) ms · p95 \(m.frames.p95MS) ms"
                if let cpu = m.cpuPercent { result += " · CPU \(cpu) %" }
                if let ram = m.peakMiB { result += " · pico \(ram) MiB" }
                result += "\n"
            }
            diagnostic = CameraCheck()
            FileHandle.standardOutput.write(Data(result.utf8))
        }
        generation += 1
        clock?.invalidate()
        clock = nil
        shortcut.uninstall()
        resetGesture()
        mode = .off
        camera.stop()
        viewfinder.frame = nil
        tracking = .empty
        plan = .off
        meter = FrameMeter()
        processSample = nil
        metrics = nil
        waitingForHand = false
        settings = nil
        notice = reason
    }

    func check(at now: TimeInterval) {
        if feedback != nil, now >= feedbackUntil { feedback = nil }
        guard mode != .off else { return }
        if testingCamera, let report = diagnostic.report(at: now) {
            lastCheck = report
            stop(report.summary)
            return
        }
        if now - lastFrame > (mode == .starting ? 25 : 3) {
            stop("La cámara dejó de responder. Comprueba que esté disponible y vuelve a iniciarla.")
        } else if mode == .preview && now - lastHand >= 60 {
            stop("La cámara se apagó tras un minuto sin detectar una mano.")
        } else if controlling {
            if now - lastFrame > 0.30 {
                pause("Control pausado por retraso de la cámara.")
            } else if now - lastHand > 5 {
                pause("Control pausado tras cinco segundos sin detectar tu mano.")
            } else if !driver.isAuthorized {
                pause("Se perdió el permiso de Accesibilidad.")
                settings = .accessibility
            }
        }
    }

    func receive(_ frame: CameraFrame, now: TimeInterval) {
        let time = frame.timestamp
        guard mode != .off, time.isFinite, time > lastFrame, (0...0.30).contains(now - time) else { return }
        // A busy main queue can delay both the frame callback and the watchdog.
        if controlling, time - lastFrame > 0.30 {
            pause("Control pausado por retraso de la cámara.")
        }
        guard mode != .off else { return }
        if mode == .starting {
            mode = .preview
            lastHand = time
        }
        lastFrame = time
        let rendered = frame.image != nil && visibility != .hidden
        if rendered { viewfinder.frame = frame }
        if visibility != .hidden {
            if processSample == nil { processSample = ProcessSample.read(at: now) }
            if let sample = meter.record(captured: time, received: now, rendered: rendered) {
                let current = ProcessSample.read(at: now)
                let cpu = processSample.flatMap { current?.utilization(since: $0) }
                let next = RuntimeMetrics(frames: sample, cpuPercent: cpu, peakMiB: current?.peakMiB)
                if metrics != next { metrics = next }
                processSample = current
            }
        }

        let next: Tracking
        if frame.multipleHands {
            next = .multiple
        } else if let pose = frame.pose {
            next = pose.isTrackable ? .single : .incomplete
        } else {
            next = .empty
        }
        if tracking != next { tracking = next }
        if next == .multiple, controlling {
            pause("Detecté dos manos. Deja solo una a la vista y reactiva el control.")
        }
        guard mode != .off else { return }
        if next == .single { lastHand = time }
        let waiting = !controlling && time - lastHand >= 1.5
        if waiting != waitingForHand {
            waitingForHand = waiting
            configureBudget()
        }
        guard !controlling || time >= ignoreUntil else { return }
        let commands = engine.update(next == .single ? frame.pose : nil, at: time)
        if visibility != .hidden, gesture != engine.gesture { gesture = engine.gesture }
        if testingCamera {
            diagnostic.record(captured: time, received: now, rendered: rendered,
                              hand: next == .single, gesture: gesture != .idle)
        }
        for command in commands {
            if controlling && !driver.send(command) {
                pause("No se pudo enviar la acción. Revisa Accesibilidad y la distribución del teclado.")
                return
            }
            if visibility != .hidden, let label = command.feedback {
                feedback = label
                feedbackUntil = now + 0.65
            }
        }
    }
}

private extension Command {
    var feedback: String? {
        switch self {
        case .click: return "Clic"
        case .back: return "Atrás"
        case .forward: return "Adelante"
        case .zoomIn: return "Ampliar +"
        case .zoomOut: return "Reducir −"
        default: return nil
        }
    }
}
