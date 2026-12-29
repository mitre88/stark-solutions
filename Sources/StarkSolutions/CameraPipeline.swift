import AVFoundation
import CoreImage
import QuartzCore
import StarkCore
import Vision

struct CameraFrame {
    /// Upright camera pixels. The viewer mirrors once, independently of Vision.
    var preview: CVPixelBuffer?
    let pose: HandPose?
    let multipleHands: Bool
    let hands: [HandPose]
    let lighting: SceneLight
    /// Host time at capture, before inference and UI scheduling.
    let timestamp: TimeInterval

    init(preview: CVPixelBuffer?, pose: HandPose?, multipleHands: Bool, timestamp: TimeInterval,
         pair: [HandPose] = [], lighting: SceneLight = .normal) {
        self.preview = preview
        self.pose = multipleHands ? nil : pose
        self.multipleHands = multipleHands
        self.hands = multipleHands ? Array(pair.prefix(2)) : pose.map { [$0] } ?? []
        self.lighting = lighting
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
    func start(plan: CapturePlan, onFrame: @escaping (CameraFrame) -> Void, onError: @escaping (String) -> Void) {
        stop()
        let stream = CameraStream(queue: queue, analysisQueue: analysisQueue, plan: plan, onFrame: onFrame, onError: onError)
        self.stream = stream
        queue.async { stream.open() }
    }

    @MainActor
    func update(_ plan: CapturePlan) {
        stream?.update(plan)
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
    private var scheduler = FrameScheduler()

    // The main queue can be busy. Keep only the newest frame for delivery.
    private enum State { case active, failed, cancelled }
    private let lock = NSLock()
    private var state = State.active
    private var captureClock: CMClock?
    private var plan: CapturePlan
    private var latest: CameraFrame?
    private var isActive: Bool { lock.withLock { state == .active } }

    init(queue: DispatchQueue, analysisQueue: DispatchQueue, plan: CapturePlan,
         onFrame: @escaping (CameraFrame) -> Void, onError: @escaping (String) -> Void) {
        self.queue = queue
        self.analysisQueue = analysisQueue
        self.plan = plan
        self.onFrame = onFrame
        self.onError = onError
    }

    func update(_ next: CapturePlan) {
        lock.withLock {
            plan = next
            if next.previewFPS == 0 { latest?.preview = nil }
        }
        if next.previewFPS == 0 {
            analysisQueue.async { [weak self] in self?.analyzer.discardSurfaces() }
        }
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
        let (active, clock, budget) = lock.withLock { (state == .active, captureClock, plan) }
        guard active, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        var timestamp = CACurrentMediaTime()
        if let clock {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            let seconds = CMSyncConvertTime(pts, from: clock, to: CMClockGetHostTimeClock()).seconds
            if seconds.isFinite { timestamp = min(timestamp, seconds) }
        }
        guard CACurrentMediaTime() - timestamp < 0.25 else { return }
        let work = scheduler.work(at: timestamp, plan: budget)
        guard work != .skip else { return }
        autoreleasepool {
            do {
                let frame = try analyzer.analyze(buffer, at: timestamp, drawPreview: work == .trackAndDraw)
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
            if plan.previewFPS == 0 { latest?.preview = nil }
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
    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private var surfaces: PreviewSurfaces
    private let request = VNDetectHumanHandPoseRequest()
    private var nextMeter = -Double.infinity
    private var lighting: SceneLight = .normal

    init(surfaces: PreviewSurfaces = PreviewSurfaces()) {
        self.surfaces = surfaces
        request.maximumHandCount = 2
    }

    func discardSurfaces() { surfaces.discard() }

    func analyze(_ buffer: CVPixelBuffer, at timestamp: TimeInterval, drawPreview: Bool = true) throws -> CameraFrame {
        if timestamp >= nextMeter {
            nextMeter = timestamp + 0.50
            lighting = SceneLight.measure(buffer, previous: lighting)
        }
        // Reuse the capture surface directly. For adjusted exposure, render
        // once into a bounded surface shared by Vision and the viewer.
        let corrected = lighting.correction.map { ev in
            CIImage(cvPixelBuffer: buffer).applyingFilter("CIExposureAdjust", parameters: ["inputEV": ev])
        }
        let preview: CVPixelBuffer?
        if !drawPreview {
            preview = nil
        } else if corrected == nil && CVPixelBufferGetIOSurface(buffer) != nil {
            // Returning to the direct path releases the exposure pool.
            surfaces.discard()
            preview = buffer
        } else {
            preview = surfaces.acquire(for: buffer)
            if let preview { context.render(corrected ?? CIImage(cvPixelBuffer: buffer), to: preview) }
        }
        if let corrected, preview == nil {
            // No display work when hidden or when all preview surfaces are busy.
            try VNImageRequestHandler(ciImage: corrected, orientation: .up,
                                      options: [.ciContext: context]).perform([request])
        } else {
            try VNImageRequestHandler(cvPixelBuffer: preview ?? buffer, orientation: .up).perform([request])
        }
        let observations = request.results ?? []
        let width = Double(CVPixelBufferGetWidth(buffer))
        let height = Double(CVPixelBufferGetHeight(buffer))
        var poses = [HandPose]()
        for observation in observations.prefix(2) {
            let detected = try observation.recognizedPoints(.all)
            var points: [StarkCore.Joint: CGPoint] = [:]
            for (key, joint) in Self.joints {
                guard let point = detected[key] else { continue }
                points[joint] = Self.previewPoint(point.location, confidence: point.confidence)
            }
            if !points.isEmpty {
                poses.append(HandPose(points: points, aspectRatio: width / height))
            }
        }
        return CameraFrame(preview: preview, pose: poses.first, multipleHands: observations.count > 1,
                           timestamp: timestamp, pair: poses, lighting: lighting)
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

/// Confined to the analysis queue. Bound allocation even if AppKit falls
/// behind. An exhausted pool skips one preview and never stalls tracking.
struct PreviewSurfaces {
    typealias Allocator = (CVPixelBufferPool, CFDictionary, inout CVPixelBuffer?) -> CVReturn
    private let allocate: Allocator
    private var pool: CVPixelBufferPool?
    private var size = CGSize.zero
    private static let limit = [kCVPixelBufferPoolAllocationThresholdKey: 4] as CFDictionary

    init(allocate: @escaping Allocator = { CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, $0, $1, &$2) }) {
        self.allocate = allocate
    }

    mutating func discard() {
        pool = nil
        size = .zero
    }

    mutating func acquire(for buffer: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let next = CGSize(width: width, height: height)
        if pool == nil || next != size {
            let attributes: [CFString: Any] = [
                kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()
            ]
            guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess else {
                discard()
                return nil
            }
            size = next
        }
        guard let pool else { return nil }
        var output: CVPixelBuffer?
        let status = allocate(pool, Self.limit, &output)
        if status == kCVReturnWouldExceedAllocationThreshold { return nil }
        guard status == kCVReturnSuccess, let output else {
            discard()
            return nil
        }
        return output
    }
}

/// Read a sparse grid twice per second. Use the camera's Y plane when
/// possible. Apply a bounded software correction without locking the device
/// exposure or changing the image supplied to other camera clients.
enum SceneLight {
    case normal, dark, bright

    var correction: Double? {
        switch self {
        case .normal: return nil
        case .dark: return 0.85
        case .bright: return -0.50
        }
    }

    static func measure(_ buffer: CVPixelBuffer, previous: SceneLight) -> Self {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        let planar = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        guard planar || format == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return .normal }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let data = planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer)
        guard let data else { return .normal }
        let row = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        var sum = 0
        for i in 0..<9 {
            let pixels = data.advanced(by: row * ((2 * i + 1) * h / 18)).assumingMemoryBound(to: UInt8.self)
            for j in 0..<16 {
                let x = (2 * j + 1) * w / 32
                if planar {
                    sum += Int(pixels[x])
                } else {
                    let b = Int(pixels[x * 4]), g = Int(pixels[x * 4 + 1]), r = Int(pixels[x * 4 + 2])
                    sum += (r * 54 + g * 183 + b * 19) >> 8
                }
            }
        }
        let light = sum / 144
        if light < (previous == .dark ? 78 : 63) { return .dark }
        if light > (previous == .bright ? 184 : 204) { return .bright }
        return .normal
    }
}
