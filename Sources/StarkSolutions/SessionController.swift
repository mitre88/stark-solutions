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
    enum Tracking { case empty, single, multiple }
    enum PrivacyPane: String { case camera = "Camera", accessibility = "Accessibility" }

    @Published private(set) var mode = Mode.off
    @Published private(set) var tracking = Tracking.empty
    @Published private(set) var gesture = Gesture.idle
    @Published private(set) var fps = 0
    @Published private(set) var notice: String?
    @Published private(set) var settings: PrivacyPane?
    @Published private(set) var feedback: String?
    let viewfinder = Viewfinder()
    @Published private(set) var testingCamera = false
    private var testStarted: TimeInterval?
    private var testedFrames = 0
    private var trackedFrames = 0
    private var recognizedFrames = 0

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
    private var rateStart: TimeInterval = 0
    private var frameCount = 0

    init(driver: EventOutput, shortcut: StopShortcut) {
        self.driver = driver
        self.shortcut = shortcut
    }

    var controlling: Bool { mode == .controlling }
    var running: Bool { mode == .preview || controlling }

    /// Optional, time-limited preview for checking hardware. Only aggregate counts
    /// go to the invoking terminal. No images or landmarks are exported.
    func runCameraCheck() {
        guard mode == .off else { return }
        testStarted = nil
        testedFrames = 0
        trackedFrames = 0
        recognizedFrames = 0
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

    func showSettings() {
        guard let settings,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(settings.rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func beginCapture(_ run: Int) {
        startPreview(at: CACurrentMediaTime())
        clock = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(at: CACurrentMediaTime()) }
        }
        if let clock { RunLoop.main.add(clock, forMode: .common) }
        camera.start(onFrame: { [weak self] frame in
            guard let self, self.generation == run else { return }
            self.receive(frame, now: CACurrentMediaTime())
        }, onError: { [weak self] message in
            guard let self, self.generation == run else { return }
            self.stop(message)
        })
    }

    func startPreview(at now: TimeInterval) {
        lastFrame = now
        rateStart = now
        frameCount = 0
        mode = .starting
    }

    func toggleControl(now: TimeInterval = CACurrentMediaTime()) {
        if controlling { pause(); return }
        guard !testingCamera, mode == .preview, now - lastFrame <= 0.30, tracking != .multiple else { return }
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
    }

    func pause(_ reason: String? = nil) {
        shortcut.uninstall()
        resetGesture()
        if controlling { mode = .preview }
        notice = reason
        settings = nil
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
            let result = (reason ?? "Prueba cancelada.") + "\n"
            FileHandle.standardOutput.write(Data(result.utf8))
        }
        generation += 1
        clock?.invalidate()
        clock = nil
        pause(reason)
        mode = .off
        camera.stop()
        viewfinder.frame = nil
        tracking = .empty
        fps = 0
    }

    func check(at now: TimeInterval) {
        if feedback != nil, now >= feedbackUntil { feedback = nil }
        guard mode != .off else { return }
        if testingCamera, let testStarted, now - testStarted >= 10 {
            stop("Prueba de 10 s · \(testedFrames) imágenes analizadas, \(trackedFrames) con una mano y \(recognizedFrames) con un gesto reconocido.")
            return
        }
        if now - lastFrame > (mode == .starting ? 25 : 3) {
            stop("La cámara dejó de responder. Comprueba que esté disponible y vuelve a iniciarla.")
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
        if mode == .starting { mode = .preview }
        lastFrame = time
        viewfinder.frame = frame
        frameCount += 1
        if time - rateStart >= 1 {
            fps = Int((Double(frameCount) / (time - rateStart)).rounded())
            frameCount = 0
            rateStart = time
        }

        let next: Tracking = frame.multipleHands ? .multiple : (frame.pose == nil ? .empty : .single)
        if tracking != next { tracking = next }
        if next == .multiple, controlling {
            pause("Detecté dos manos. Deja solo una a la vista y reactiva el control.")
        }
        if next == .single { lastHand = time }
        guard !controlling || time >= ignoreUntil else { return }
        let commands = engine.update(next == .single ? frame.pose : nil, at: time)
        if gesture != engine.gesture { gesture = engine.gesture }
        if testingCamera {
            if testStarted == nil { testStarted = now }
            testedFrames += 1
            if next == .single { trackedFrames += 1 }
            if gesture != .idle { recognizedFrames += 1 }
        }
        for command in commands {
            if controlling && !driver.send(command) {
                pause("No se pudo enviar la acción. Revisa Accesibilidad y la distribución del teclado.")
                return
            }
            if let label = command.feedback {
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
