import Foundation

/// Stateful but independent of capture, UI and system event posting.
/// Feed monotonically increasing timestamps in seconds, including frames with no hand.
public struct GestureEngine {
    public private(set) var gesture: Gesture = .idle

    private var previousTime: TimeInterval?
    private var candidate: Gesture = .idle
    private var since: TimeInterval = 0
    private var anchor = CGPoint.zero
    private var cursor = CGPoint.zero
    private var verticalSpan = 0.66
    private var lastPoint = 0.0
    private var dragOrigin = CGPoint.zero
    private var pinchConfirmed = false
    private var zoomReference = 0.0
    private var lastZoom = 0.0
    private var didSwipe = false

    private let options: MotionOptions
    private var lastTarget: CGPoint?
    private var velocity = CGPoint.zero
    private var momentum = CGPoint.zero
    private var touch: Double { options.calibration?.contact ?? 0.26 }
    private var releaseGap: Double { max(0.42, touch + 0.14) }
    private var horizontalSpan: Double {
        guard let c = options.calibration else { return 0.62 }
        return c.far.x - c.near.x
    }

    public init(options: MotionOptions = MotionOptions()) { self.options = options }

    /// Execute any returned mouse-up before disabling output or stopping capture.
    public mutating func reset() -> [Command] {
        let release = gesture == .dragging
        self = GestureEngine(options: options)
        return release ? [.dragEnd] : []
    }

    public mutating func update(_ pose: HandPose?, at time: TimeInterval) -> [Command] {
        guard time.isFinite, let pose, let hand = Sample(pose) else { return reset() }
        let dt = time - (previousTime ?? time - 1.0 / 30)
        guard dt > 0, dt <= 0.24 else { return reset() }
        previousTime = time

        if gesture == .pinching || gesture == .dragging {
            return continuePinch(hand, time, dt)
        }

        // A fist or a hand that entered the frame already pinched must never click.
        if gesture == .pointing && time - lastPoint > 0.30 { return reset() }
        if gesture == .pointing && hand.shape == .pointing && hand.gap <= touch {
            gesture = .pinching
            since = time
            anchor = hand.center
            dragOrigin = cursor
            pinchConfirmed = false
            return []
        }

        let next = hand.intent(continuing: gesture, contact: touch)
        if candidate != next {
            candidate = next
            gesture = .idle
            momentum = .zero
            velocity = .zero
            lastTarget = nil
            since = time
        }
        guard next != .idle, time - since >= 0.10 else { return [] }

        if gesture != next {
            gesture = next
            anchor = hand.center
            didSwipe = false
            zoomReference = hand.gap
            lastZoom = time - 1
            if gesture == .pointing {
                // Leave space for the wrist even at the bottom of the display.
                // Lock the mapping until the user lifts and points again.
                if let c = options.calibration {
                    verticalSpan = c.far.y - c.near.y
                } else {
                    verticalSpan = min(0.66, max(0.34, 0.82 - 2 * hand.palm))
                }
                lastPoint = time
                cursor = screenPoint(hand.index)
                lastTarget = cursor
                return [.move(cursor)]
            }
            return []
        }

        switch gesture {
        case .pointing:
            // Freeze the target while the index curls towards the thumb.
            guard hand.gap > 0.48, hand.indexExtended else { return [] }
            lastPoint = time
            return follow(screenPoint(hand.index), dt, dragging: false)
        case .scrolling:
            let dx = hand.center.x - anchor.x
            let dy = hand.center.y - anchor.y
            let x = abs(dx) > 0.005 ? Int(dx * 1_900 * options.scrollSpeed) : 0
            let y = abs(dy) > 0.006 ? Int(-dy * 1_400 * options.scrollSpeed) : 0
            if x == 0 && y == 0 {
                // Coast only with a fresh, valid V pose. No background timers
                // can continue scrolling after the user relaxes their hand.
                guard options.inertia, dt < 0.14 else { momentum = .zero; return [] }
                let decay = exp(-dt * 13)
                momentum = CGPoint(x: momentum.x * decay, y: momentum.y * decay)
                let mx = Int(momentum.x * dt), my = Int(momentum.y * dt)
                return mx == 0 && my == 0 ? [] : [.scroll(dx: mx, dy: my)]
            }
            if x != 0 { anchor.x = hand.center.x }
            if y != 0 { anchor.y = hand.center.y }
            if options.inertia {
                func speed(_ value: Int) -> Double {
                    min(650, max(-650, Double(value) / max(0.02, dt) * 0.46))
                }
                momentum = CGPoint(x: speed(x), y: speed(y))
            }
            return [.scroll(dx: min(110, max(-110, x)), dy: min(110, max(-110, y)))]
        case .swiping:
            guard !didSwipe else { return [] }
            if time - since > 0.80 {
                since = time
                anchor = hand.center
                return []
            }
            let dx = hand.center.x - anchor.x
            let dy = hand.center.y - anchor.y
            guard abs(dx) > 0.10, abs(dx) > 1.7 * abs(dy) else { return [] }
            didSwipe = true
            return [dx > 0 ? .back : .forward]
        case .zooming:
            let delta = hand.gap - zoomReference
            let interval = abs(delta) > options.zoomStep * 2 ? 0.10 : 0.14
            guard abs(delta) >= options.zoomStep, time - lastZoom >= interval else { return [] }
            lastZoom = time
            zoomReference = hand.gap
            return [delta > 0 ? .zoomIn : .zoomOut]
        default:
            return []
        }
    }

    private mutating func continuePinch(_ hand: Sample, _ time: TimeInterval, _ dt: TimeInterval) -> [Command] {
        guard hand.shape == .pointing else { return reset() }
        let duration = time - since
        let dx = hand.center.x - anchor.x
        let dy = hand.center.y - anchor.y
        let travel = hypot(dx * hand.aspect, dy) / hand.palm
        if hand.gap > releaseGap {
            // A release may be the first sample across the drag threshold. Allow
            // that single interval at 12–30 Hz, never a stall or a displaced hand.
            // At 12 Hz the scheduler spans three 29.97 Hz frames. Allow
            // scheduling jitter but reject a gap of four camera frames.
            guard gesture == .pinching, pinchConfirmed, travel <= 0.16,
                  duration <= 0.45, dt <= 0.125 else { return reset() }
            if hand.indexExtended {
                // An intentional release is already a pointing pose. Preserve the
                // cursor and reach for a second pinch without a second dwell.
                gesture = .pointing
                lastPoint = time
                since = time
                lastTarget = nil
                velocity = .zero
            } else {
                _ = reset()
            }
            return [.click]
        }

        pinchConfirmed = true
        var commands: [Command] = []
        if gesture == .pinching {
            guard duration >= 0.36 || (duration >= 0.10 && travel > 0.16) else { return [] }
            gesture = .dragging
            commands.append(.dragStart)
        }
        // Move relative to the place we actually pressed, not the bent fingertip.
        let target = CGPoint(x: dragOrigin.x + dx / horizontalSpan, y: dragOrigin.y + dy / verticalSpan)
        return commands + follow(target, dt, dragging: true)
    }

    private func screenPoint(_ index: CGPoint) -> CGPoint {
        let origin = options.calibration?.near ?? CGPoint(x: 0.19, y: 0.12)
        return bounded(CGPoint(x: (index.x - origin.x) / horizontalSpan, y: (index.y - origin.y) / verticalSpan))
    }

    private func bounded(_ p: CGPoint) -> CGPoint {
        CGPoint(x: max(0, min(1, p.x)), y: max(0, min(1, p.y)))
    }

    private mutating func follow(_ target: CGPoint, _ dt: TimeInterval, dragging: Bool) -> [Command] {
        var proposed = bounded(target)
        defer { lastTarget = bounded(target) }
        if options.prediction, !dragging, let last = lastTarget, (0.012...0.10).contains(dt) {
            let vx = (target.x - last.x) / dt, vy = (target.y - last.y) / dt
            let speed = hypot(vx, vy)
            // Project only consistent movement by up to 12 ms and 1.6% of
            // screen extent. Reverse motion, a hold or a pinch ends the lead.
            if (0.12...3.0).contains(speed), vx * velocity.x + vy * velocity.y > 0 {
                let lead = min(0.012, 0.016 / speed)
                proposed = bounded(CGPoint(x: target.x + vx * lead, y: target.y + vy * lead))
            }
            velocity = CGPoint(x: vx, y: vy)
        } else { velocity = .zero }
        let delta = CGPoint(x: proposed.x - cursor.x, y: proposed.y - cursor.y)
        let distance = hypot(delta.x, delta.y)
        guard distance > 0.0015 + options.smoothing * 0.005 else { return [] }
        // A time-based low pass follows large moves faster than small corrections.
        let alpha = 1 - exp(-dt * min(45, 9 + 250 * distance) * (1.5 - options.smoothing))
        cursor = bounded(CGPoint(x: cursor.x + delta.x * alpha, y: cursor.y + delta.y * alpha))
        return [dragging ? .drag(cursor) : .move(cursor)]
    }
}

public extension HandPose {
    /// A few visible fingertips cannot keep an unattended session armed.
    var isTrackable: Bool { Sample(self) != nil }
}

struct Sample {
    let aspect: Double
    let palm: Double
    let gap: Double
    let index: CGPoint
    let center: CGPoint
    let indexExtended: Bool
    let shape: Gesture

    init?(_ pose: HandPose) {
        let p = pose.points
        let ratio = pose.aspectRatio
        guard (0.4...3).contains(ratio),
              p.values.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }),
              let wrist = p[.wrist], let base = p[.middleMCP],
              let thumb = p[.thumbTip], let tip = p[.indexTip], let knuckle = p[.indexPIP],
              let middle = p[.middleTip], let midPIP = p[.middlePIP],
              let ring = p[.ringTip], let ringPIP = p[.ringPIP],
              let little = p[.littleTip], let littlePIP = p[.littlePIP] else { return nil }

        // Distances use frame-height units, then palm units, to account for both
        // camera aspect ratio and the user's distance from the lens.
        func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
            hypot((a.x - b.x) * ratio, a.y - b.y)
        }
        let scale = distance(wrist, base)
        guard (0.05...0.65).contains(scale) else { return nil }
        func extended(_ end: CGPoint, _ joint: CGPoint) -> Bool {
            distance(wrist, end) - distance(wrist, joint) > 0.16 * scale
        }
        aspect = ratio
        palm = scale
        gap = distance(thumb, tip) / scale
        index = tip
        indexExtended = extended(tip, knuckle)
        center = CGPoint(x: (wrist.x + base.x) / 2, y: (wrist.y + base.y) / 2)

        switch (extended(middle, midPIP), extended(ring, ringPIP), extended(little, littlePIP)) {
        case (false, false, false): shape = distance(wrist, tip) > 0.90 * scale ? .pointing : .idle
        case (true, false, false): shape = indexExtended ? .scrolling : .idle
        case (true, true, false): shape = indexExtended ? .swiping : .idle
        case (true, true, true): shape = .zooming
        default: shape = .idle
        }
    }

    func intent(continuing current: Gesture, contact: Double) -> Gesture {
        switch shape {
        case .pointing where current != .pointing && (!indexExtended || gap <= 0.48): return .idle
        case .zooming where current != .zooming && gap > contact: return .idle
        default: return shape
        }
    }
}
