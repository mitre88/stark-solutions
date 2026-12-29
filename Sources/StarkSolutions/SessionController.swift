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
    func resetInput()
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

/// A counter update only invalidates the readouts, not the menu or the studio.
@MainActor
final class MetricsStore: ObservableObject {
    @Published private(set) var current: RuntimeMetrics?

    func update(_ value: RuntimeMetrics?) {
        if value != current { current = value }
    }
}

@MainActor
final class SessionController: ObservableObject {
    enum Mode { case off, starting, preview, controlling }
    enum Tracking { case empty, incomplete, single, multiple, pair }
    enum PrivacyPane: String { case camera = "Camera", accessibility = "Accessibility" }

    @Published private(set) var mode = Mode.off
    @Published private(set) var tracking = Tracking.empty
    @Published private(set) var gesture = Gesture.idle
    @Published private(set) var profile: PerformanceProfile
    @Published private(set) var allowHiddenControl: Bool
    @Published private(set) var limit: EnergyLimit
    @Published private(set) var plan: CapturePlan = .off
    @Published private(set) var visibility: WindowVisibility = .front
    let readings = MetricsStore()
    @Published private(set) var waitingForHand = false
    @Published private(set) var notice: String?
    @Published private(set) var settings: PrivacyPane?
    @Published private(set) var feedback: String?
    let viewfinder = Viewfinder()
    @Published private(set) var testingCamera = false
    @Published private(set) var lastCheck: CameraCheck.Report?
    @Published private(set) var page = Page.guide
    @Published private(set) var controls: ControlSettings
    @Published private(set) var signMode = false
    @Published private(set) var activeProfile: AppProfile?
    @Published private(set) var selectedDisplay: CGDirectDisplayID?
    @Published private(set) var lighting = SceneLight.normal
    let lab = LabSession()
    let practice = PracticeSession()
    var badge: ((String?, CGDirectDisplayID?) -> Void)?
    var readVisibility: (() -> WindowVisibility?)?
    private var activeBundle: String?
    private var paired = false
    private var pairEngine = PairZoom()
    private var signRecognizer = SignRecognizer()
    private var lastAction: TimeInterval = 0
    private var lastSpecial = -Double.infinity
    private var badgeText: String?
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
        let saved = ControlSettings.load(preferences)
        controls = saved
        engine = GestureEngine(options: saved.motion)
        profile = PerformanceProfile(rawValue: preferences?.string(forKey: "profile") ?? "") ?? .balanced
        allowHiddenControl = preferences?.object(forKey: "allowHiddenControl") as? Bool ?? true
    }

    func navigate(_ next: Page) {
        guard page != next else { return }
        if mode != .off && (page == .signs || next == .signs) { stop() }
        if !next.canControl {
            if controlling { pause() }
            if next.inSettings && mode != .off { stop() }
        }
        lab.reset()
        practice.cancelDrag()
        if !controlling { resetGesture() }
        page = next
        if !next.canControl { signMode = false }
        if settings == nil && !testingCamera { notice = nil }
    }

    func edit(_ apply: (inout ControlSettings) -> Void) {
        var value = controls
        apply(&value)
        guard value != controls else { return }
        if controlling { pause("Se pausó el control al cambiar la configuración.") }
        let changedHand = controls.hand != value.hand
        controls = value
        if changedHand { lab.reset() }
        if controls.signs.isEmpty { signMode = false }
        controls.save(preferences)
        activeProfile = activeBundle.flatMap { controls.apps[$0] }
        resetGesture()
    }

    func beginLab(_ activity: LabSession.Activity) {
        guard !controlling, !testingCamera, page.inLab,
              (page == .calibration && activity == .calibrating)
                || (page == .signs && (activity == .learning || activity == .testing)) else { return }
        guard activity != .learning || controls.signs.count < 3 else { return }
        dismissNotice()
        lab.begin(activity)
        if mode == .off { start() }
    }

    func saveCalibration() {
        guard page == .calibration, let result = lab.calibration else { return }
        edit { $0.calibration = result }
        lab.finish("Calibración guardada para la mano \(controls.hand.title.lowercased()).")
    }

    func saveSign(_ name: String, action: MappedAction) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        guard page == .signs, !title.isEmpty, let shape = lab.draft,
              controls.signs.count < 3, action != .disabled,
              !controls.signs.contains(where: { $0.shape.overlaps(shape) }) else { return }
        edit { $0.signs.append(PersonalSign(name: title, shape: shape, action: action)) }
        lab.finish("Se guardó \(title). Prueba la señal aquí antes de usarla.")
    }

    func useSigns(_ enabled: Bool) {
        guard !controlling, page.canControl, !testingCamera, !enabled || !controls.signs.isEmpty else { return }
        signMode = enabled
        resetGesture()
    }

    func changeTarget(_ identifier: String?, at now: TimeInterval = CACurrentMediaTime()) {
        guard identifier != activeBundle else { return }
        activeBundle = identifier
        let next = identifier.flatMap { controls.apps[$0] }
        if activeProfile != next { activeProfile = next }
        guard controlling else { return }
        // Finish any drag in progress, and never carry a candidate click
        // across an application change.
        resetGesture()
        ignoreUntil = now + 0.40
    }

    func selectDisplay(_ id: CGDirectDisplayID?) {
        guard selectedDisplay != id else { return }
        if controlling { pause("Cambió la pantalla. Vuelve a activar el control.") }
        selectedDisplay = id
        (driver as? MacEventDriver)?.selectedDisplay = id
        resetGesture()
    }

    func screensChanged(_ ids: [CGDirectDisplayID]) {
        if let selectedDisplay, !ids.contains(selectedDisplay) { selectDisplay(nil) }
        else if controlling { pause("Cambió la distribución de pantallas. Vuelve a activar el control.") }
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
        readings.update(nil)
        meter = FrameMeter()
        processSample = nil
    }

    var controlling: Bool { mode == .controlling }
    var running: Bool { mode == .preview || controlling }

    /// Optional, time-limited preview for checking hardware. Only aggregate counts
    /// go to the invoking terminal. No images or landmarks are exported.
    func runCameraCheck() {
        guard mode == .off, page.canControl else { return }
        signMode = false
        diagnostic = CameraCheck()
        testingCamera = true
        start()
        let run = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            guard let self, self.generation == run, self.testingCamera else { return }
            if AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
                self.stop("Prueba cancelada. Revisa el permiso de cámara y pulsa Probar 10 s.")
                self.settings = .camera
            } else { self.stop("La prueba caducó. Pulsa Probar 10 s para repetirla.") }
        }
    }

    func start() {
        guard mode == .off, !page.inSettings, page != .signs || lab.activity != .idle else { return }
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
        guard page.canControl, !testingCamera, mode == .preview, visibility != .hidden,
              tracking != .multiple, !signMode || !controls.signs.isEmpty else { return }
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
        lastAction = now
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
        driver.resetInput()
        engine = GestureEngine(options: controls.motion)
        pairEngine = PairZoom()
        paired = false
        signRecognizer = SignRecognizer(requireNeutral: signMode)
        lastSpecial = -.infinity
        if badgeText != nil { badge?(nil, nil); badgeText = nil }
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
                if let power = m.powerMW { result += " · proceso \(power) mW" }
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
        signMode = false
        lighting = .normal
        lab.cancelRecording()
        practice.cancelDrag()
        viewfinder.frame = nil
        tracking = .empty
        plan = .off
        meter = FrameMeter()
        processSample = nil
        readings.update(nil)
        waitingForHand = false
        settings = nil
        notice = reason
    }

    func check(at now: TimeInterval) {
        if feedback != nil, now >= feedbackUntil { feedback = nil }
        // AppKit may coalesce visibility changes. Reuse this active-session
        // timer instead of waking the process when the camera is off.
        if mode != .off, let current = readVisibility?() { setVisibility(current) }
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
            } else if now - lastAction > 60 {
                pause("Control pausado tras un minuto sin acciones.")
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
        let rendered = frame.preview != nil && visibility != .hidden
        if rendered {
            viewfinder.frame = frame
        } else if let last = viewfinder.frame, time - last.timestamp >= 0.25 {
            // Short preview gaps are normal at reduced drawing rates. Avoid a
            // frozen hand if the viewer cannot allocate surfaces for longer.
            viewfinder.frame = nil
        }
        if visibility != .hidden {
            if processSample == nil { processSample = ProcessSample.read(at: now) }
            if let sample = meter.record(captured: time, received: now, rendered: rendered) {
                let current = ProcessSample.read(at: now)
                let cpu = processSample.flatMap { current?.utilization(since: $0) }
                let power = processSample.flatMap { current?.milliwatts(since: $0) }
                let next = RuntimeMetrics(frames: sample, cpuPercent: cpu, peakMiB: current?.peakMiB, powerMW: power)
                readings.update(next)
                processSample = current
            }
        }

        if visibility != .hidden && lighting != frame.lighting { lighting = frame.lighting }
        let next: Tracking
        if frame.multipleHands {
            next = controls.pairZoom && !signMode && !testingCamera
                && PairZoom.distance(frame.hands) != nil ? .pair : .multiple
        } else if let pose = frame.pose {
            next = pose.isTrackable ? .single : .incomplete
        } else {
            next = .empty
        }
        if tracking != next {
            // An active drag already emits its own release when tracking is lost.
            if controlling && engine.gesture != .dragging && (next == .empty || next == .incomplete) {
                driver.resetInput()
            }
            tracking = next
        }
        if next == .multiple, controlling {
            pause("Detecté dos manos. Deja solo una a la vista y reactiva el control.")
        } else if paired && next != .pair && controlling {
            pause("Terminó el zoom a dos manos. Reactiva el control para continuar.")
        } else if next == .pair && engine.gesture == .dragging && controlling {
            pause("Se soltó el arrastre al entrar la segunda mano.")
        }
        guard mode != .off else { return }
        if next == .single || next == .pair { lastHand = time }
        let waiting = !controlling && time - lastHand >= 1.5
        if waiting != waitingForHand {
            waitingForHand = waiting
            configureBudget()
        }
        guard !controlling || time >= ignoreUntil else { return }
        let hand = next == .single ? frame.pose : nil
        if page == .calibration || page == .signs {
            let wasActive = lab.activity != .idle
            lab.receive(hand, at: time, signs: controls.signs)
            // Keep the draft in memory for explicit confirmation, but do not
            // keep the camera running while the user names it or reads a result.
            if wasActive && lab.activity == .idle { stop() }
            return
        }
        if page.inSettings { return }
        let commands: [Command]
        let recognized: Gesture
        if next == .pair {
            if !paired {
                resetGesture()
                practice.cancelDrag()
                paired = true
            }
            commands = pairEngine.update(frame.hands, at: time)
            recognized = pairEngine.active ? .zooming : .idle
        } else if signMode {
            recognized = .idle
            if let index = signRecognizer.update(hand, templates: controls.signs.map(\.shape), at: time),
               let action = controls.signs[index].action.command {
                commands = [action]
            } else { commands = [] }
        } else {
            if paired { resetGesture() }
            let raw = engine.update(hand, at: time)
            recognized = engine.gesture
            if page == .practice || testingCamera { commands = raw }
            else {
                let layout = controls.actions(for: activeBundle)
                commands = raw.compactMap { command in
                    if layout.tap != .click {
                        switch command {
                        case .dragStart, .drag, .dragEnd: return nil
                        default: break
                        }
                    }
                    return layout.translate(command)
                }
            }
        }
        if (visibility != .hidden || controls.showBadge), gesture != recognized { gesture = recognized }
        if testingCamera {
            diagnostic.record(captured: time, received: now, rendered: rendered,
                              hand: next == .single, gesture: gesture != .idle)
        }
        if page == .practice {
            if hand == nil { practice.cancelDrag() }
            for command in commands { practice.accept(command) }
            return
        }
        for command in commands {
            if recognized == .zooming, command != .zoomIn && command != .zoomOut {
                guard time - lastSpecial >= 0.48 else { continue }
                lastSpecial = time
            }
            if controlling && page.canControl && !testingCamera && !driver.send(command) {
                if (command == .back || command == .forward) && driver.isAuthorized {
                    pause("Navegación en pausa. No hay un atajo compatible con esta app y el teclado actual.")
                } else {
                    pause("No se pudo enviar la acción. Revisa Accesibilidad y la distribución del teclado.")
                }
                return
            }
            if controlling { lastAction = time }
            if (visibility != .hidden || controls.showBadge), let label = command.feedback {
                feedback = label
                feedbackUntil = now + 0.65
            }
        }
        if controlling && controls.showBadge {
            let label = feedback ?? Guide(gesture)?.title(for: controls.actions(for: activeBundle))
                ?? (signMode ? "Mis señales" : (next == .empty ? "Buscando mano" : "Control activo"))
            if badgeText != label { badgeText = label; badge?(label, selectedDisplay) }
        }
    }
}

private extension Command {
    var feedback: String? {
        switch self {
        case .system(let action): return action.title
        case .click: return "Clic"
        case .doubleClick: return "Doble clic"
        case .rightClick: return "Clic secundario"
        case .back: return "Atrás"
        case .forward: return "Adelante"
        case .zoomIn: return "Ampliar +"
        case .zoomOut: return "Reducir −"
        default: return nil
        }
    }
}
