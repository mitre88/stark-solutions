import AVFoundation
import CoreImage
import QuartzCore
import StarkCore
import Vision

struct CameraFrame {
    let image: CGImage
    let pose: HandPose?
    let multipleHands: Bool
    /// Host time at capture, before inference and UI scheduling.
    let timestamp: TimeInterval

    init(image: CGImage, pose: HandPose?, multipleHands: Bool, timestamp: TimeInterval) {
        self.image = image
        self.pose = multipleHands ? nil : pose
        self.multipleHands = multipleHands
        self.timestamp = timestamp
    }
}

/// Each start owns a distinct stream. Closing it invalidates its callbacks
/// immediately, while the blocking AVFoundation calls stay on a serial queue.
final class CameraPipeline {
    private let queue = DispatchQueue(label: "StarkSolutions.camera", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "StarkSolutions.vision", qos: .userInitiated)
    private var stream: CameraStream?

    static var hasBuiltInCamera: Bool { builtInCamera != nil }

    fileprivate static var builtInCamera: AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices.first { $0.isConnected && !$0.isContinuityCamera }
    }

    @MainActor
    func start(onFrame: @escaping (CameraFrame) -> Void, onError: @escaping (String) -> Void) {
        stop()
        let stream = CameraStream(queue: queue, analysisQueue: analysisQueue, onFrame: onFrame, onError: onError)
        self.stream = stream
        queue.async { stream.open() }
    }

    @MainActor
    func stop() {
        stream?.cancel()
        stream = nil
    }

    deinit { stream?.cancel() }
}

// Session and analysis each have their own serial queue. The lock protects all
// shared mutable state, and the UI callbacks run exclusively on main.
private final class CameraStream: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue: DispatchQueue
    private let analysisQueue: DispatchQueue
    private let onFrame: (CameraFrame) -> Void
    private let onError: (String) -> Void

    // Session configuration and teardown must not wait for Vision's cold start.
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var observers: [NSObjectProtocol] = []
    // Accessed only on analysisQueue.
    private lazy var analyzer = HandAnalyzer()

    // The main queue can be busy. Keep only the newest frame for delivery.
    private enum State { case active, failed, cancelled }
    private let lock = NSLock()
    private var state = State.active
    private var captureClock: CMClock?
    private var latest: CameraFrame?
    private var isActive: Bool { lock.withLock { state == .active } }

    init(queue: DispatchQueue, analysisQueue: DispatchQueue,
         onFrame: @escaping (CameraFrame) -> Void, onError: @escaping (String) -> Void) {
        self.queue = queue
        self.analysisQueue = analysisQueue
        self.onFrame = onFrame
        self.onError = onError
    }

    func open() {
        guard isActive else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            return fail("Permite el acceso a la cámara en Ajustes del Sistema.")
        }
        guard let device = CameraPipeline.builtInCamera, !device.isSuspended else {
            return fail("No se encontró una cámara integrada disponible. Abre la tapa de la MacBook.")
        }

        let session = AVCaptureSession()
        self.session = session
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            return fail("No se pudo abrir la cámara integrada. Cierra otras apps de cámara y vuelve a intentar.")
        }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        let output = AVCaptureVideoDataOutput()
        self.output = output
        output.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(output) else {
            return fail("No se pudo configurar el video de la cámara integrada.")
        }
        session.addOutput(output)
        // Prefer a Vision-compatible YUV buffer over a full BGRA conversion.
        let formats = [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                       kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                       kCVPixelFormatType_32BGRA]
        if let format = formats.first(where: output.availableVideoPixelFormatTypes.contains) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format]
        }
        guard let connection = output.connection(with: .video) else {
            return fail("La cámara integrada no ofrece una conexión de video.")
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        output.setSampleBufferDelegate(self, queue: analysisQueue)

        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: session, queue: nil
            ) { [weak self] _ in
                self?.fail("Se interrumpió la cámara. Vuelve a iniciar la vista previa.")
            })
        }

        guard isActive else { return }
        session.startRunning()
        let clock = session.synchronizationClock
        lock.withLock { captureClock = clock }
        if !session.isRunning { fail("No se pudo iniciar la cámara integrada. Vuelve a intentarlo.") }
    }

    func cancel() {
        let needsCleanup = lock.withLock {
            guard state != .cancelled else { return false }
            state = .cancelled
            latest = nil
            return true
        }
        guard needsCleanup else { return }
        queue.async {
            for observer in self.observers { NotificationCenter.default.removeObserver(observer) }
            self.observers.removeAll()
            self.output?.setSampleBufferDelegate(nil, queue: nil)
            self.session?.stopRunning()
            self.output = nil
            self.session = nil
        }
    }

    private func fail(_ message: String) {
        let shouldNotify = lock.withLock {
            guard state == .active else { return false }
            state = .failed
            latest = nil
            return true
        }
        guard shouldNotify else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lock.withLock({ self.state == .failed }) else { return }
            self.cancel()
            self.onError(message)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isActive, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        var timestamp = CACurrentMediaTime()
        if let clock = lock.withLock({ captureClock }) {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            let seconds = CMSyncConvertTime(pts, from: clock, to: CMClockGetHostTimeClock()).seconds
            if seconds.isFinite { timestamp = min(timestamp, seconds) }
        }
        guard CACurrentMediaTime() - timestamp < 0.25 else { return }
        autoreleasepool {
            do {
                let frame = try analyzer.analyze(buffer, at: timestamp)
                deliver(frame)
            } catch {
                fail("No se pudo analizar la imagen de la cámara. Vuelve a iniciar la vista previa.")
            }
        }
    }

    private func deliver(_ frame: CameraFrame) {
        let schedule = lock.withLock {
            guard state == .active else { return false }
            let needsDelivery = latest == nil
            latest = frame
            return needsDelivery
        }
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let frame = self.lock.withLock {
                defer { self.latest = nil }
                return self.latest
            }
            guard let frame, CACurrentMediaTime() - frame.timestamp < 0.25 else { return }
            self.onFrame(frame)
        }
    }
}

/// Input is the unmirrored, upright video output of a built-in Mac camera.
/// Keep the preview and landmarks paired from the very same pixel buffer.
final class HandAnalyzer {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let request = VNDetectHumanHandPoseRequest()
    private enum AnalysisError: Error { case previewUnavailable }

    init() { request.maximumHandCount = 2 }

    func analyze(_ buffer: CVPixelBuffer, at timestamp: TimeInterval) throws -> CameraFrame {
        try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up).perform([request])
        let observations = request.results ?? []
        let mirror = CIImage(cvPixelBuffer: buffer).oriented(.upMirrored)
        guard let image = context.createCGImage(mirror, from: mirror.extent) else {
            throw AnalysisError.previewUnavailable
        }
        var pose: HandPose?
        if observations.count == 1 {
            let detected = try observations[0].recognizedPoints(.all)
            var points: [StarkCore.Joint: CGPoint] = [:]
            for (key, joint) in Self.joints {
                guard let point = detected[key] else { continue }
                points[joint] = Self.previewPoint(point.location, confidence: point.confidence)
            }
            if !points.isEmpty {
                pose = HandPose(points: points, aspectRatio: Double(image.width) / Double(image.height))
            }
        }
        return CameraFrame(image: image, pose: pose, multipleHands: observations.count > 1, timestamp: timestamp)
    }

    static func previewPoint(_ location: CGPoint, confidence: Float) -> CGPoint? {
        guard confidence >= 0.35, (0...1).contains(location.x), (0...1).contains(location.y) else { return nil }
        // Vision uses a lower-left origin. The mirrored preview starts at the top left.
        return CGPoint(x: 1 - location.x, y: 1 - location.y)
    }

    private static let joints: [VNHumanHandPoseObservation.JointName: StarkCore.Joint] = [
        .wrist: .wrist,
        .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
        .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
        .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
        .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip
    ]
}
