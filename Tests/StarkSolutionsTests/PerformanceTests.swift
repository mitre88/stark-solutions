import XCTest
@testable import StarkSolutions

final class PerformanceTests: XCTestCase {
    private func plan(_ profile: PerformanceProfile = .balanced, _ visibility: WindowVisibility = .front,
                      control: Bool = false, background: Bool = true, idle: Bool = false,
                      limit: EnergyLimit = .normal) -> CapturePlan {
        CapturePlan.resolve(profile: profile, visibility: visibility, controlling: control,
                            allowHiddenControl: background, waitingForHand: idle, limit: limit)
    }

    func testProfilesAndPressureKeepTrackingAboveTheGestureTimeout() {
        for (profile, fps) in [(PerformanceProfile.saver, 15), (.balanced, 24), (.responsive, 30)] {
            XCTAssertEqual(plan(profile), CapturePlan(analysisFPS: fps, previewFPS: fps))
            XCTAssertLessThanOrEqual(plan(profile, idle: true).analysisFPS, 10)
            XCTAssertEqual(plan(profile, control: true, idle: true).analysisFPS, fps)
            XCTAssertEqual(plan(profile, limit: .lowPower).analysisFPS, 15)
            XCTAssertEqual(plan(profile, limit: .hot).analysisFPS, 12)
            XCTAssertEqual(plan(profile, control: true, limit: .critical), .off)
            XCTAssertGreaterThan(plan(profile, idle: true).analysisFPS, 5)
        }
    }

    func testBackgroundPoliciesDistinguishCoveredFromVisible() {
        XCTAssertEqual(plan(.balanced, .behind), CapturePlan(analysisFPS: 12, previewFPS: 12))
        XCTAssertEqual(plan(.balanced, .behind, control: true), CapturePlan(analysisFPS: 24, previewFPS: 12))
        XCTAssertEqual(plan(.balanced, .hidden), .off)
        XCTAssertEqual(plan(.balanced, .hidden, control: true), CapturePlan(analysisFPS: 20, previewFPS: 0))
        XCTAssertEqual(plan(.balanced, .hidden, control: true, background: false), .off)
        XCTAssertEqual(plan(.responsive, .hidden, control: true, limit: .hot),
                       CapturePlan(analysisFPS: 12, previewFPS: 0))
    }

    func testDeadlineSamplingWorksAtFractionalRatiosAndSkipsPreviews() {
        for input in [30, 60] {
            for config in [plan(), plan(.saver), plan(.responsive), plan(.balanced, .behind, control: true),
                           plan(.balanced, .hidden, control: true), plan(idle: true), .off] {
                var scheduler = FrameScheduler()
                var processed = 0
                var drawn = 0
                for index in 0..<(10 * input) {
                    let t = 100 + Double(index) / Double(input)
                    let work = scheduler.work(at: t, plan: config)
                    if work != .skip { processed += 1 }
                    if work == .trackAndDraw { drawn += 1 }
                }
                XCTAssertEqual(processed, config.analysisFPS * 10, "\(input) → \(config)")
                XCTAssertEqual(drawn, config.previewFPS * 10, "\(input) → \(config)")
            }
        }
    }

    func testNoBurstAfterAGapOrReorderedInput() {
        var scheduler = FrameScheduler()
        XCTAssertEqual(scheduler.work(at: .nan, plan: plan()), .skip)
        XCTAssertEqual(scheduler.work(at: 0.2, plan: plan()), .trackAndDraw)
        XCTAssertEqual(scheduler.work(at: 0.2, plan: plan()), .skip)
        XCTAssertEqual(scheduler.work(at: 0.1, plan: plan()), .skip)
        XCTAssertEqual(scheduler.work(at: 2.4, plan: plan()), .trackAndDraw)
        XCTAssertEqual(scheduler.work(at: 2.405, plan: plan()), .skip)
        XCTAssertEqual(scheduler.work(at: 2.45, plan: .off), .skip)
        XCTAssertEqual(scheduler.work(at: 2.46, plan: plan()), .trackAndDraw)
    }

    func testMeterMeasuresLatencyPercentilesAndDrawsSeparately() {
        var meter = FrameMeter()
        XCTAssertNil(meter.record(captured: 2, received: 1, rendered: false))
        XCTAssertNil(meter.record(captured: 0, received: 0, rendered: false))
        var samples: [FrameMetrics] = []
        for index in 1...20 {
            let now = Double(index) / 20
            let sample = meter.record(captured: now - Double(index) / 1000, received: now, rendered: index % 2 == 0)
            if let sample { samples.append(sample) }
        }
        XCTAssertEqual(samples, [FrameMetrics(framesPerSecond: 20, previewsPerSecond: 10, latencyMS: 10, p95MS: 19)])
    }

    func testProcessTimeIsRelativeToOneCoreAndRejectsBadIntervals() {
        let a = ProcessSample(time: 7, cpuSeconds: 4, peakMiB: 46)
        let b = ProcessSample(time: 9, cpuSeconds: 7, peakMiB: 50)
        XCTAssertEqual(b.utilization(since: a), 150)
        XCTAssertNil(a.utilization(since: b))
        XCTAssertNil(b.utilization(since: b))
    }

    func testReportIncludesOnlyFramesInTenSecondInterval() throws {
        var check = CameraCheck()
        XCTAssertNil(check.report(at: 123))
        for i in 0...200 {
            let time = 11 + Double(i) / 20
            check.record(captured: time - 0.012, received: time, rendered: i % 2 == 0,
                         hand: i % 4 == 0, gesture: i % 8 == 0)
        }
        XCTAssertNil(check.report(at: 20.99))
        let report = try XCTUnwrap(check.report(at: 21.04))
        XCTAssertEqual(report.frameCount, 200)
        XCTAssertEqual(report.trackedCount, 50)
        XCTAssertEqual(report.gestureCount, 25)
        XCTAssertEqual(report.metrics.frames,
                       FrameMetrics(framesPerSecond: 20, previewsPerSecond: 10, latencyMS: 12, p95MS: 12))
    }
}

extension PerformanceTests {
    func testGuideExplainsCustomBindingsAndDisabledDrag() {
        let media = LayoutPreset.media.layout
        XCTAssertEqual(Guide.click.title(for: media), media.tap.title)
        XCTAssertEqual(Guide.drag.title(for: media), "Arrastre desactivado")
        XCTAssertTrue(Guide.swipe.steps(for: media)[1].text.contains(media.left.title))
        XCTAssertTrue(Guide.zoom.steps(for: media)[1].text.contains(media.open.title))
        XCTAssertTrue(Guide.zoom.steps(for: media)[2].text.contains(media.close.title))
        XCTAssertEqual(Guide.pairSteps.count, 3)
        for preset in LayoutPreset.allCases {
            for guide in Guide.allCases { XCTAssertEqual(guide.steps(for: preset.layout).count, 3) }
        }
    }

    func testAveragePowerUsesTheProcessEnergyDeltaOnlyWhenAvailable() {
        let a = ProcessSample(time: 1, cpuSeconds: 4, peakMiB: 70, energyNJ: 1_000_000)
        let b = ProcessSample(time: 3, cpuSeconds: 5, peakMiB: 73, energyNJ: 441_000_000)
        let missing = ProcessSample(time: 4, cpuSeconds: 6, peakMiB: 78)
        let reset = ProcessSample(time: 4, cpuSeconds: 6, peakMiB: 78, energyNJ: 20)
        XCTAssertEqual(b.milliwatts(since: a), 220)
        XCTAssertNil(b.milliwatts(since: b))
        XCTAssertNil(missing.milliwatts(since: a))
        XCTAssertNil(reset.milliwatts(since: b))
    }

    func testLayoutTranslationAndInvalidPreferencesAreSafe() throws {
        let name = "ControlSettings." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("broken".utf8), forKey: "controls.v3")
        XCTAssertEqual(ControlSettings.load(defaults), ControlSettings())
        var settings = ControlSettings()
        settings.layout.tap = .disabled
        settings.apps["org.example.music"] = AppProfile(name: "Audio", preset: .media)
        settings.speed = 400
        settings.appearance = .dark
        settings.save(defaults)
        let saved = ControlSettings.load(defaults)
        XCTAssertEqual(saved.appearance, .dark)
        XCTAssertEqual(saved.speed, 2)
        XCTAssertNil(saved.actions(for: nil).translate(.click))
        XCTAssertEqual(saved.actions(for: "org.example.music").translate(.zoomIn), .system(.volumeUp))
        XCTAssertEqual(saved.actions(for: "unknown").translate(.zoomIn), .zoomIn)
    }
}
