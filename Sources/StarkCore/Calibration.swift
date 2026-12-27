import Foundation

/// Coordinates are in the mirrored camera frame. No camera images or raw
/// landmarks are needed to persist the user's reach and contact threshold.
public struct HandCalibration: Codable, Equatable, Sendable {
    public let near: CGPoint
    public let far: CGPoint
    public let contact: Double

    public init?(near: CGPoint, far: CGPoint, contact: Double) {
        self.near = near
        self.far = far
        self.contact = contact
        guard isValid else { return nil }
    }

    public var isValid: Bool {
        [near.x, near.y, far.x, far.y].allSatisfy { (0...1).contains($0) }
            && far.x - near.x >= 0.24 && far.y - near.y >= 0.17
            && (0.17...0.36).contains(contact)
    }
}

public struct MotionOptions: Equatable, Sendable {
    public var calibration: HandCalibration?
    public var smoothing: Double
    public var prediction: Bool
    public var inertia: Bool
    public var zoomStep: Double
    public var scrollSpeed: Double

    public init(calibration: HandCalibration? = nil, smoothing: Double = 0.5,
                prediction: Bool = true, inertia: Bool = false,
                zoomStep: Double = 0.22, scrollSpeed: Double = 1) {
        self.calibration = calibration?.isValid == true ? calibration : nil
        self.smoothing = max(0, min(1, smoothing))
        self.prediction = prediction
        self.inertia = inertia
        self.zoomStep = max(0.15, min(0.38, zoomStep))
        self.scrollSpeed = max(0.5, min(2, scrollSpeed))
    }
}

/// The first two holds describe comfortable reach. The third measures a
/// deliberate pinch, independent of palm size, to set click and zoom hysteresis.
public struct CalibrationRun {
    public enum Step: Equatable { case upperLeft, lowerRight, pinch, complete }
    public private(set) var step: Step = .upperLeft
    public private(set) var progress: Double = 0
    public private(set) var result: HandCalibration?
    private var first = CGPoint.zero
    private var last = CGPoint.zero
    private var start = 0.0
    private var previous: TimeInterval?
    private var samples = [CGPoint]()
    private var gaps = [Double]()

    public init() {}

    private mutating func clearHold() {
        samples.removeAll(keepingCapacity: true)
        gaps.removeAll(keepingCapacity: true)
        progress = 0
    }

    public mutating func update(_ pose: HandPose?, at time: TimeInterval) {
        guard result == nil else { return }
        guard time.isFinite, let pose, let hand = Sample(pose) else {
            clearHold()
            previous = nil
            return
        }
        if let previous, time <= previous || time - previous > 0.24 { clearHold() }
        previous = time
        let p = hand.index
        let pointing = hand.shape == .pointing && hand.indexExtended && hand.gap > 0.48
        let valid: Bool
        switch step {
        case .upperLeft: valid = pointing && p.x < 0.45 && p.y < 0.43
        case .lowerRight: valid = pointing && p.x > 0.55 && p.y > 0.43
            && p.x - first.x >= 0.24 && p.y - first.y >= 0.17
        case .pinch: valid = hand.gap < 0.32 && (hand.shape == .pointing || hand.shape == .zooming)
        case .complete: return
        }
        guard valid else { clearHold(); return }
        if let origin = samples.first, hypot(p.x - origin.x, p.y - origin.y) > 0.045 { clearHold() }
        if samples.isEmpty { start = time }
        if samples.count < 90 { samples.append(p); gaps.append(hand.gap) }
        progress = min(1, (time - start) / 0.60)
        guard progress >= 1, samples.count >= 5 else { return }
        let mid = samples.count / 2
        let median = CGPoint(x: samples.map(\.x).sorted()[mid], y: samples.map(\.y).sorted()[mid])
        switch step {
        case .upperLeft:
            first = median
            step = .lowerRight
        case .lowerRight:
            last = median
            step = .pinch
        case .pinch:
            result = HandCalibration(near: first, far: last, contact: min(0.36, max(0.17, gaps.sorted()[mid] + 0.085)))
            step = result == nil ? .upperLeft : .complete
        case .complete: break
        }
        clearHold()
        if result != nil { progress = 1 }
    }
}

/// Two hands have a separate, zoom-only path. Pinch with both hands, hold,
/// then change the distance between palms. No pointer output is possible.
public struct PairZoom {
    private var reference: Double?
    private var start: TimeInterval = 0
    private var previous: TimeInterval?
    private var lastStep: TimeInterval = -.infinity
    public private(set) var active = false

    public init() {}

    public static func distance(_ poses: [HandPose]) -> Double? {
        guard poses.count == 2, let a = Sample(poses[0]), let b = Sample(poses[1]),
              a.gap < 0.35, b.gap < 0.35,
              abs(a.center.x - b.center.x) > 0.14,
              abs(a.center.y - b.center.y) < 0.32,
              abs(a.aspect - b.aspect) < 0.01 else { return nil }
        return hypot(a.center.x - b.center.x, (a.center.y - b.center.y) / a.aspect)
    }

    public mutating func update(_ poses: [HandPose], at time: TimeInterval) -> [Command] {
        guard time.isFinite, let span = Self.distance(poses) else { self = PairZoom(); return [] }
        defer { previous = time }
        if let previous, time <= previous || time - previous > 0.24 { self = PairZoom() }
        guard let reference else { self.reference = span; start = time; return [] }
        let change = span - reference
        if !active {
            if abs(change) > 0.04 { self.reference = span; start = time }
            if time - start >= 0.32 { active = true; self.reference = span }
            return []
        }
        guard abs(change) >= 0.055, time - lastStep >= 0.16 else { return [] }
        self.reference = span
        lastStep = time
        return [change > 0 ? .zoomIn : .zoomOut]
    }
}
