import CoreVideo
import Foundation
import QuartzCore

/// No capture session, AppKit event sink or recorded inputs. Use the same buffer
/// and cadence for the original and new analyzers, in separate fresh processes.
@main
struct OfflineProfile {
    struct Failure: Error { let reason: String }

    static func makeBuffer(mode: String) throws -> CVPixelBuffer {
        let width = 1280, height = 720
        var result: CVPixelBuffer?
        let properties = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  properties, &result) == kCVReturnSuccess, let buffer = result,
              CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else {
            throw Failure(reason: "Cannot create YUV buffer")
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let uv = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else {
            throw Failure(reason: "Missing YUV plane")
        }
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let base = mode == "dark" ? 26 : (mode == "bright" ? 206 : 32)
        let levels = mode == "dark" || mode == "bright" ? 29 : 190
        for row in 0..<height {
            let pixels = y.advanced(by: row * rowBytes).assumingMemoryBound(to: UInt8.self)
            for column in 0..<width {
                pixels[column] = UInt8(base + (column / 12 + row / 8) % levels)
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
        #if COMPARE
        // The camera rotates through capture buffers. Keep two recent results
        // alive as if a consumer and a pending delivery each held a preview.
        let inputs = try (0..<4).map { _ in try makeBuffer(mode: mode) }
        var nextInput = 0
        var recent = [CameraFrame]()
        recent.reserveCapacity(2)
        #else
        let buffer = try makeBuffer(mode: mode)
        #endif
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
                #if COMPARE
                let buffer = inputs[nextInput]
                nextInput = (nextInput + 1) % inputs.count
                #endif
                #if ORIGINAL
                _ = try analyzer.analyze(buffer, at: time)
                draws += 1
                #else
                let frame = try analyzer.analyze(buffer, at: time, drawPreview: draw)
                #if COMPARE
                if draw {
                    if recent.count == 2 { recent.removeFirst() }
                    recent.append(frame)
                }
                #endif
                #if BASELINE || PREVIOUS
                if frame.image != nil { draws += 1 }
                #else
                if frame.preview != nil { draws += 1 }
                #endif
                #if !PREVIOUS
                let expected: SceneLight = mode == "dark" ? .dark : (mode == "bright" ? .bright : .normal)
                guard frame.lighting == expected else { throw Failure(reason: "Unexpected exposure path") }
                #endif
                #endif
            }
        }
        for _ in 0..<10 { try analyze(0, draw: mode != "hidden") }
        draws = 0
        guard let startUsage = ProcessSample.read(at: CACurrentMediaTime()) else { throw Failure(reason: "No CPU metrics") }
        let start = CACurrentMediaTime()
        // The real-time profile drops late samples. Paired comparisons instead
        // stretch the run to keep the same workload without a catch-up burst.
        var slip = 0.0
        for index in 0..<(duration * 30) {
            let time = Double(index) / 30
            let wait = start + time + slip - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            #if COMPARE
            if wait < 0 { slip -= wait }
            #else
            if CACurrentMediaTime() - start - time > 1.0 / 30 { continue }
            #endif
            let work = mode == "original" ? .trackAndDraw : scheduler.work(at: time, plan: plan)
            guard work != .skip else { continue }
            let begin = CACurrentMediaTime()
            try analyze(time, draw: work == .trackAndDraw)
            durations.append((CACurrentMediaTime() - begin) * 1_000)
        }
        let wait = start + Double(duration) + slip - CACurrentMediaTime()
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        let elapsed = CACurrentMediaTime() - start
        guard let endUsage = ProcessSample.read(at: CACurrentMediaTime()) else { throw Failure(reason: "No CPU metrics") }
        guard !durations.isEmpty else { throw Failure(reason: "No samples delivered") }
        #if COMPARE
        guard durations.count == duration * plan.analysisFPS, draws == duration * plan.previewFPS,
              recent.count == min(2, draws) else {
            throw Failure(reason: "Comparison workloads differ")
        }
        #endif
        durations.sort()
        let p95 = durations[Int(ceil(Double(durations.count) * 0.95)) - 1]
        var result: [String: Any] = [
            "mode": mode, "round": round, "seconds": elapsed, "analyses": durations.count, "previews": draws,
            "cpuSeconds": endUsage.cpuSeconds - startUsage.cpuSeconds, "peakMiB": endUsage.peakMiB,
            "medianMS": durations[(durations.count - 1) / 2], "p95MS": p95
        ]
        #if BASELINE
        result["analyzer"] = "5e0cbb3"
        #elseif !ORIGINAL && !PREVIOUS
        result["analyzer"] = "current"
        #endif
        #if COMPARE
        result["inputBuffers"] = inputs.count
        result["retainedPreviews"] = recent.count
        result["cpuMSPerAnalysis"] = (endUsage.cpuSeconds - startUsage.cpuSeconds) * 1000 / Double(durations.count)
        if let startEnergy = startUsage.energyNJ, let endEnergy = endUsage.energyNJ, endEnergy >= startEnergy {
            result["energyMJ"] = Double(endEnergy - startEnergy) / 1_000_000
        }
        #endif
        if let power = endUsage.milliwatts(since: startUsage) {
            result["processMW"] = power
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
    }
}
