import Foundation

/// Timing budgets never persist camera contents or runtime counters.
enum PerformanceProfile: String, CaseIterable, Sendable {
    case saver, balanced, responsive

    var name: String {
        switch self {
        case .saver: return "Ahorro"
        case .balanced: return "Equilibrado"
        case .responsive: return "Fluido"
        }
    }

    var activeFPS: Int {
        switch self {
        case .saver: return 15
        case .balanced: return 24
        case .responsive: return 30
        }
    }
}

enum WindowVisibility: Sendable {
    case front, behind, hidden
}

enum EnergyLimit: Sendable {
    case normal, lowPower, hot, critical

    static var current: Self {
        let process = ProcessInfo.processInfo
        switch process.thermalState {
        case .critical: return .critical
        case .serious: return .hot
        default: return process.isLowPowerModeEnabled ? .lowPower : .normal
        }
    }
}

/// Software budgets, not requested camera hardware formats. Do not reconfigure
/// the shared camera when switching between apps or when a hand leaves the frame.
struct CapturePlan: Equatable, Sendable {
    let analysisFPS: Int
    let previewFPS: Int

    static let off = CapturePlan(analysisFPS: 0, previewFPS: 0)

    static func resolve(profile: PerformanceProfile, visibility: WindowVisibility,
                        controlling: Bool, allowHiddenControl: Bool,
                        waitingForHand: Bool, limit: EnergyLimit) -> Self {
        if limit == .critical { return .off }
        if visibility == .hidden && !(controlling && allowHiddenControl) { return .off }

        var rate = profile.activeFPS
        if waitingForHand && !controlling {
            rate = profile == .saver ? 8 : 10
        } else if visibility == .hidden {
            rate = min(rate, profile == .responsive ? 24 : 20)
        } else if visibility == .behind && !controlling {
            rate = min(rate, 12)
        }
        if limit == .lowPower { rate = min(rate, 15) }
        if limit == .hot { rate = min(rate, 12) }
        let preview: Int
        switch visibility {
        case .front: preview = rate
        case .behind: preview = min(rate, 12)
        case .hidden: preview = 0
        }
        return CapturePlan(analysisFPS: rate, previewFPS: preview)
    }
}

/// A deadline advances from the previous deadline, not from the last sample.
/// This avoids degrading a 24 Hz target to 15 Hz on a 30 Hz camera.
struct FrameGate {
    private var interval: TimeInterval = 0
    private var deadline: TimeInterval?
    private var previous: TimeInterval?

    mutating func admit(_ time: TimeInterval, fps: Int) -> Bool {
        guard time.isFinite, fps > 0 else {
            self = FrameGate()
            return false
        }
        if let previous, time <= previous { return false }
        previous = time
        let step = 1 / Double(fps)
        guard let due = deadline, step == interval else {
            interval = step
            deadline = time + step
            return true
        }
        // Allow small differences between camera and host clocks.
        guard time + 0.001 >= due else { return false }
        deadline = time - due >= step ? time + step : due + step
        return true
    }
}

struct FrameMetrics: Equatable {
    let framesPerSecond: Int
    let previewsPerSecond: Int
    let latencyMS: Int
    let p95MS: Int
}

/// A bounded, one-second sample. Times include capture, Vision and handoff to
/// the main queue. They exclude display refresh and the target app's response.
struct FrameMeter {
    private var start: TimeInterval?
    private var latencies: [Double] = []
    private var previews = 0

    mutating func record(captured: TimeInterval, received: TimeInterval, rendered: Bool) -> FrameMetrics? {
        guard received.isFinite, captured.isFinite, received >= captured else { return nil }
        guard let start, received >= start else {
            self = FrameMeter()
            self.start = received
            return nil
        }
        latencies.append((received - captured) * 1_000)
        if rendered { previews += 1 }
        let duration = received - start
        guard duration >= 1 || latencies.count >= 120 else { return nil }
        defer {
            self.start = received
            latencies.removeAll(keepingCapacity: true)
            previews = 0
        }
        guard duration > 0.001 else { return nil }
        latencies.sort()
        let last = latencies.count - 1
        return FrameMetrics(
            framesPerSecond: Int((Double(latencies.count) / duration).rounded()),
            previewsPerSecond: Int((Double(previews) / duration).rounded()),
            latencyMS: Int(latencies[last / 2].rounded()),
            p95MS: Int(latencies[Int(ceil(0.95 * Double(latencies.count))) - 1].rounded())
        )
    }
}

struct FrameScheduler {
    enum Work: Equatable { case skip, track, trackAndDraw }
    private var analysis = FrameGate()
    private var preview = FrameGate()

    mutating func work(at time: TimeInterval, plan: CapturePlan) -> Work {
        guard analysis.admit(time, fps: plan.analysisFPS) else { return .skip }
        return preview.admit(time, fps: plan.previewFPS) ? .trackAndDraw : .track
    }
}

/// Process counters only, sampled alongside frame metrics. Nothing polls while off.
struct ProcessSample {
    let time: TimeInterval
    let cpuSeconds: Double
    let peakMiB: Int
    var energyNJ: UInt64? = nil

    static func read(at time: TimeInterval) -> Self? {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
        let seconds = Double(usage.ru_utime.tv_sec) + Double(usage.ru_stime.tv_sec)
        let micros = Double(usage.ru_utime.tv_usec) + Double(usage.ru_stime.tv_usec)
        var info = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        let energy = status == 0 && info.ri_energy_nj > 0 ? info.ri_energy_nj : nil
        return Self(time: time, cpuSeconds: seconds + micros * 1e-6,
                    peakMiB: Int(usage.ru_maxrss) / 1_048_576, energyNJ: energy)
    }

    /// Average power attributed to this process by the kernel. A missing or
    /// unsupported counter is unknown. It is not a zero-power observation.
    func milliwatts(since previous: Self) -> Int? {
        let elapsed = time - previous.time
        guard elapsed.isFinite, elapsed >= 0.20, let energyNJ, let old = previous.energyNJ,
              energyNJ >= old else { return nil }
        return Int((Double(energyNJ - old) / elapsed / 1_000_000).rounded())
    }

    /// 100% is one core. A multithreaded process can exceed that value.
    func utilization(since previous: Self) -> Int? {
        let elapsed = time - previous.time
        let change = cpuSeconds - previous.cpuSeconds
        guard elapsed.isFinite, change.isFinite, elapsed >= 0.20, change >= 0 else { return nil }
        return Int((100 * change / elapsed).rounded())
    }
}

struct RuntimeMetrics: Equatable {
    let frames: FrameMetrics
    let cpuPercent: Int?
    let peakMiB: Int?
    var powerMW: Int? = nil
}
