import CoreVideo
import Foundation
import QuartzCore

/// No capture session, AppKit event sink or recorded inputs. Use the same buffer
/// and cadence for the original and new analyzers, in separate fresh processes.
@main
struct OfflineProfile {
    struct Failure: Error { let reason: String }

    static func makeBuffer() throws -> CVPixelBuffer {
        let width = 1280, height = 720
        var result: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  nil, &result) == kCVReturnSuccess, let buffer = result,
              CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else {
            throw Failure(reason: "Cannot create YUV buffer")
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let uv = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else {
            throw Failure(reason: "Missing YUV plane")
        }
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for row in 0..<height {
            let pixels = y.advanced(by: row * rowBytes).assumingMemoryBound(to: UInt8.self)
            for column in 0..<width {
                pixels[column] = UInt8(32 + (column / 12 + row / 8) % 190)
            }
        }
        memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * height / 2)
        return buffer
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 4, let duration = Int(arguments[2]), (1...30).contains(duration),
              let round = Int(arguments[3]) else { throw Failure(reason: "Use ./scripts/profile.sh") }
        let mode = arguments[1]
        let analyzer = HandAnalyzer()
        let buffer = try makeBuffer()
        let plan = CapturePlan.resolve(
            profile: mode == "saver" ? .saver : (mode == "responsive" ? .responsive : .balanced),
            visibility: mode == "hidden" ? .hidden : .front, controlling: mode == "hidden",
            allowHiddenControl: true, waitingForHand: mode == "idle", limit: .normal
        )
        var scheduler = FrameScheduler()
        var draws = 0
        var durations = [Double]()
        func analyze(_ time: Double, draw: Bool) throws {
            try autoreleasepool {
                #if ORIGINAL
                _ = try analyzer.analyze(buffer, at: time)
                draws += 1
                #else
                let frame = try analyzer.analyze(buffer, at: time, drawPreview: draw)
                if frame.image != nil { draws += 1 }
                #endif
            }
        }
        for _ in 0..<10 { try analyze(0, draw: mode != "hidden") }
        draws = 0
        guard let startUsage = ProcessSample.read(at: CACurrentMediaTime()) else { throw Failure(reason: "No CPU metrics") }
        let start = CACurrentMediaTime()
        // Pace a fixed 30 Hz stream, dropping overdue samples instead of queuing.
        for index in 0..<(duration * 30) {
            let time = Double(index) / 30
            let wait = start + time - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            if CACurrentMediaTime() - start - time > 1.0 / 30 { continue }
            let work = mode == "original" ? .trackAndDraw : scheduler.work(at: time, plan: plan)
            guard work != .skip else { continue }
            let begin = CACurrentMediaTime()
            try analyze(time, draw: work == .trackAndDraw)
            durations.append((CACurrentMediaTime() - begin) * 1_000)
        }
        let wait = start + Double(duration) - CACurrentMediaTime()
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        let elapsed = CACurrentMediaTime() - start
        guard let endUsage = ProcessSample.read(at: CACurrentMediaTime()) else { throw Failure(reason: "No CPU metrics") }
        guard !durations.isEmpty else { throw Failure(reason: "No samples delivered") }
        durations.sort()
        let p95 = durations[Int(ceil(Double(durations.count) * 0.95)) - 1]
        var result: [String: Any] = [
            "mode": mode, "round": round, "seconds": elapsed, "analyses": durations.count, "previews": draws,
            "cpuSeconds": endUsage.cpuSeconds - startUsage.cpuSeconds, "peakMiB": endUsage.peakMiB,
            "medianMS": durations[(durations.count - 1) / 2], "p95MS": p95
        ]
        if let power = endUsage.milliwatts(since: startUsage) {
            result["processMW"] = power
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
    }
}
