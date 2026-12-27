import Foundation

/// Aggregates only. A diagnostic never retains video, landmarks or command history.
struct CameraCheck {
    private var start: TimeInterval?
    private var initialUsage: ProcessSample?
    private var latencies: [Double] = []
    private var previews = 0
    private var hands = 0
    private var gestures = 0

    struct Report {
        let frameCount: Int
        let trackedCount: Int
        let gestureCount: Int
        let metrics: RuntimeMetrics

        var summary: String {
            "Prueba de 10 s · \(frameCount) fotogramas, \(trackedCount) con una mano completa y \(gestureCount) con un gesto reconocido."
        }
    }

    mutating func record(captured: TimeInterval, received: TimeInterval, rendered: Bool,
                         hand: Bool, gesture: Bool) {
        guard received.isFinite, captured.isFinite, received >= captured else { return }
        if start == nil {
            start = received
            initialUsage = ProcessSample.read(at: received)
        }
        guard let start, received - start < 10, latencies.count < 600 else { return }
        latencies.append((received - captured) * 1_000)
        if rendered { previews += 1 }
        if hand {
            hands += 1
            if gesture { gestures += 1 }
        }
    }

    func report(at now: TimeInterval) -> Report? {
        guard let start, now - start >= 10, !latencies.isEmpty else { return nil }
        let sorted = latencies.sorted()
        let frames = FrameMetrics(
            framesPerSecond: Int((Double(sorted.count) / 10).rounded()),
            previewsPerSecond: Int((Double(previews) / 10).rounded()),
            latencyMS: Int(sorted[(sorted.count - 1) / 2].rounded()),
            p95MS: Int(sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1].rounded())
        )
        let current = ProcessSample.read(at: now)
        let cpu = initialUsage.flatMap { current?.utilization(since: $0) }
        let power = initialUsage.flatMap { current?.milliwatts(since: $0) }
        let metrics = RuntimeMetrics(frames: frames, cpuPercent: cpu, peakMiB: current?.peakMiB, powerMW: power)
        return Report(frameCount: sorted.count, trackedCount: hands, gestureCount: gestures, metrics: metrics)
    }
}
