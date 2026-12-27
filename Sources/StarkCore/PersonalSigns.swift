import Foundation

/// Local nearest-centroid classifier for static signs. Features are lengths
/// divided by palm length, invariant to position, mirroring and camera scale.
/// Persist only the 10 rounded feature means. Never persist a pose or frame.
public struct SignTemplate: Codable, Equatable, Sendable {
    private let means: [Double]
    public var isValid: Bool { means.count == 10 && means.allSatisfy { (0...5).contains($0) } }

    fileprivate init(_ samples: [[Double]]) {
        means = (0..<10).map { index in
            let sum = samples.reduce(0.0) { $0 + $1[index] }
            return (sum * 100 / Double(samples.count)).rounded() / 100
        }
    }

    public func overlaps(_ other: SignTemplate) -> Bool { distance(other.means) < 0.24 }

    fileprivate static func features(_ pose: HandPose) -> [Double]? {
        guard let hand = Sample(pose), let wrist = pose.points[.wrist],
              let thumb = pose.points[.thumbTip] else { return nil }
        func length(_ a: CGPoint, _ b: CGPoint) -> Double {
            hypot((a.x - b.x) * hand.aspect, a.y - b.y) / hand.palm
        }
        var values = [length(thumb, wrist)]
        var last = thumb
        for tip in [Joint.indexTip, .middleTip, .ringTip, .littleTip] {
            guard let point = pose.points[tip] else { return nil }
            values.append(length(point, wrist))
            values.append(length(point, last))
            last = point
        }
        values.append(length(thumb, last))
        guard values.allSatisfy({ (0...5).contains($0) }) else { return nil }
        return values
    }

    fileprivate func distance(_ values: [Double]) -> Double {
        guard isValid, values.count == means.count else { return .infinity }
        var sum = 0.0
        for (a, b) in zip(means, values) { sum += (a - b) * (a - b) }
        return sqrt(sum / Double(values.count))
    }
}

public struct SignTraining {
    public private(set) var progress: Double = 0
    public private(set) var template: SignTemplate?
    private var samples = [[Double]]()
    private var first: TimeInterval = 0
    private var last: TimeInterval?

    public init() {}

    public mutating func update(_ pose: HandPose?, at time: TimeInterval) {
        guard template == nil else { return }
        guard time.isFinite, let pose, let sample = SignTemplate.features(pose) else {
            self = SignTraining()
            return
        }
        if let last, time <= last || time - last > 0.24 { self = SignTraining() }
        if !samples.isEmpty, SignTemplate(samples).distance(sample) > 0.13 { self = SignTraining() }
        if samples.isEmpty { first = time }
        last = time
        if samples.count < 90 { samples.append(sample) }
        progress = min(1, (time - first) / 1.20)
        if progress >= 1, samples.count >= 10 {
            template = SignTemplate(samples)
            samples.removeAll()
        }
    }
}

/// One command per hold. A tracking dropout cannot rearm a latched gesture.
/// A valid, unrecognized pose held for 350 ms is required before repeating.
public struct SignRecognizer {
    private var candidate: Int?
    private var start: TimeInterval = 0
    private var last: TimeInterval?
    private var released: TimeInterval?
    public private(set) var latched = false
    public private(set) var progress = 0.0

    public init(requireNeutral: Bool = false) { latched = requireNeutral }

    public mutating func update(_ pose: HandPose?, templates: [SignTemplate], at time: TimeInterval) -> Int? {
        guard time.isFinite, let pose, let sample = SignTemplate.features(pose) else {
            candidate = nil
            released = nil
            progress = 0
            last = nil
            return nil
        }
        if let last, time <= last || time - last > 0.24 { candidate = nil; released = nil; progress = 0 }
        last = time
        let scores = templates.indices.map { ($0, templates[$0].distance(sample)) }.sorted { $0.1 < $1.1 }
        guard let best = scores.first, best.1 < 0.16,
              scores.count == 1 || scores[1].1 - best.1 > 0.06 else {
            candidate = nil
            progress = 0
            if let score = scores.first?.1, score >= 0.23 {
                if let released, time - released >= 0.35 { latched = false }
                else if released == nil { released = time }
            } else { released = nil }
            return nil
        }
        released = nil
        guard !latched else { return nil }
        if candidate != best.0 { candidate = best.0; start = time }
        progress = min(1, (time - start) / 0.55)
        guard progress >= 1 else { return nil }
        latched = true
        return best.0
    }
}
