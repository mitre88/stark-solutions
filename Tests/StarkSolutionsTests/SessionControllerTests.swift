import AppKit
import Combine
import CoreVideo
import StarkCore
import XCTest
@testable import StarkSolutions

@MainActor
private final class TestOutput: EventOutput, StopShortcut {
    var isAuthorized = true
    var shortcutAvailable = true
    var canSend = true
    var requests = 0
    var commands: [Command] = []
    var stop: (() -> Void)?
    var holding = false

    func requestAccess() { requests += 1 }

    func send(_ command: Command) -> Bool {
        guard canSend else { return false }
        commands.append(command)
        if command == .dragStart { holding = true }
        if command == .dragEnd { holding = false }
        return true
    }

    func resetInput() {
        if holding { _ = send(.dragEnd) }
    }

    func install(_ action: @escaping () -> Void) -> Bool {
        guard shortcutAvailable else { return false }
        stop = action
        return true
    }

    func uninstall() { stop = nil }
}

final class SessionControllerTests: XCTestCase {
    private let image: CVPixelBuffer = {
        var result: CVPixelBuffer?
        CVPixelBufferCreate(nil, 16, 9, kCVPixelFormatType_32BGRA, nil, &result)
        return result!
    }()

    private func frame(_ time: Double, pinch: Bool = false, empty: Bool = false, multiple: Bool = false) -> CameraFrame {
        let y = pinch ? 0.42 : 0.30
        let pose = HandPose(points: [
            .wrist: CGPoint(x: 0.5, y: 0.6), .middleMCP: CGPoint(x: 0.5, y: 0.45),
            .thumbTip: CGPoint(x: pinch ? 0.49 : 0.4, y: y),
            .indexTip: CGPoint(x: 0.5, y: y), .indexPIP: CGPoint(x: 0.5, y: 0.37),
            .middleTip: CGPoint(x: 0.53, y: 0.49), .middlePIP: CGPoint(x: 0.53, y: 0.4),
            .ringTip: CGPoint(x: 0.56, y: 0.5), .ringPIP: CGPoint(x: 0.56, y: 0.42),
            .littleTip: CGPoint(x: 0.58, y: 0.52), .littlePIP: CGPoint(x: 0.58, y: 0.46)
        ])
        return CameraFrame(preview: image, pose: empty ? nil : pose, multipleHands: multiple, timestamp: time)
    }

    @MainActor
    private func preview(_ output: TestOutput) -> SessionController {
        let session = SessionController(driver: output, shortcut: output)
        session.startPreview(at: 0)
        session.receive(frame(0.1), now: 0.11)
        return session
    }

    @MainActor
    func testMetricsPublishOnlyToReadoutsAndIgnoreRepeatedValues() async {
        let session = preview(TestOutput())
        var studioUpdates = 0, readingsUpdates = 0
        let studio = session.objectWillChange.sink { studioUpdates += 1 }
        let readings = session.readings.objectWillChange.sink { readingsUpdates += 1 }
        defer { studio.cancel(); readings.cancel() }
        let frames = FrameMetrics(framesPerSecond: 24, previewsPerSecond: 24, latencyMS: 6, p95MS: 9)
        let sample = RuntimeMetrics(frames: frames, cpuPercent: 4, peakMiB: 50, powerMW: nil)
        session.readings.update(sample)
        session.readings.update(sample)
        XCTAssertEqual(session.readings.current, sample)
        session.readings.update(nil)
        XCTAssertEqual(readingsUpdates, 2)
        XCTAssertEqual(studioUpdates, 0)
    }

    @MainActor
    func testPreviewTracksButCannotPostOrRequestPermission() async {
        let output = TestOutput()
        let session = preview(output)
        session.receive(frame(0.24), now: 0.25)
        XCTAssertEqual(session.gesture, .pointing)
        XCTAssertEqual(session.mode, .preview)
        XCTAssertTrue(output.commands.isEmpty)
        XCTAssertEqual(output.requests, 0)
        XCTAssertNil(output.stop)
    }

    @MainActor
    func testControlRequiresFreshFramesPermissionExplicitRetryAndStopKey() async {
        let output = TestOutput()
        let session = preview(output)
        output.isAuthorized = false
        session.toggleControl(now: 0.13)
        XCTAssertEqual(output.requests, 1)
        XCTAssertEqual(session.settings, .accessibility)
        output.isAuthorized = true
        session.check(at: 0.18)
        XCTAssertFalse(session.controlling)
        output.shortcutAvailable = false
        session.toggleControl(now: 0.19)
        XCTAssertFalse(session.controlling)
        output.shortcutAvailable = true
        session.toggleControl(now: 0.51)
        XCTAssertFalse(session.controlling)
        session.receive(frame(0.53), now: 0.54)
        session.toggleControl(now: 0.55)
        XCTAssertTrue(session.controlling)
        output.stop?()
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertNil(output.stop)
        session.receive(frame(0.62), now: 0.64)
        XCTAssertNil(session.viewfinder.frame)
    }

    @MainActor
    private func startControl(_ output: TestOutput) -> SessionController {
        let session = preview(output)
        session.toggleControl(now: 0.11)
        for time in [0.22, 0.42, 0.60, 0.75] {
            session.receive(frame(time), now: time)
        }
        XCTAssertTrue(output.commands.isEmpty)
        session.receive(frame(0.88), now: 0.89)
        return session
    }

    @MainActor
    func testLossAndShutdownReleaseExactlyOnceMidDrag() async {
        for event in ["timeout", "multiple", "pause", "shortcut", "permission", "app", "empty"] {
            let output = TestOutput()
            let session = startControl(output)
            for time in [0.95, 1.06, 1.22, 1.33] {
                session.receive(frame(time, pinch: true), now: time)
            }
            XCTAssertTrue(output.holding, event)
            switch event {
            case "timeout": session.check(at: 1.65)
            case "multiple": session.receive(frame(1.40, multiple: true), now: 1.41)
            case "pause": session.pause()
            case "app": session.changeTarget("org.example.other", at: 1.40)
            case "shortcut": output.stop?()
            case "permission":
                output.isAuthorized = false
                session.check(at: 1.40)
            default: session.receive(frame(1.40, empty: true), now: 1.41)
            }
            XCTAssertFalse(output.holding, event)
            XCTAssertEqual(session.controlling, event == "empty" || event == "app", event)
            session.stop()
            XCTAssertEqual(output.commands.filter { $0 == .dragEnd }.count, 1, event)
        }
    }

    @MainActor
    func testStaleOrDelayedFrameCannotPostInput() async {
        let output = TestOutput()
        let session = startControl(output)
        XCTAssertEqual(output.commands.count, 1)
        session.receive(frame(1.01, pinch: true), now: 1.51)
        session.receive(frame(0.81, pinch: true), now: 0.89)
        XCTAssertEqual(session.viewfinder.frame?.timestamp, 0.88)
        session.receive(frame(1.60, pinch: true), now: 1.62)
        XCTAssertFalse(session.controlling)
        XCTAssertEqual(output.commands.count, 1)
        session.check(at: 4.8)
        XCTAssertEqual(session.mode, .off)
    }

    @MainActor
    func testMissingHandAndFailedEventBothDisarm() async {
        let output = TestOutput()
        let session = startControl(output)
        for time in stride(from: 1.0, to: 6.4, by: 0.2) {
            session.receive(frame(time, empty: true), now: time)
            session.check(at: time)
        }
        XCTAssertFalse(session.controlling)
        output.commands.removeAll()
        output.canSend = false
        let retry = startControl(output)
        XCTAssertFalse(retry.controlling)
    }

    @MainActor
    func testPreviewSlowsWhenIdleAndTerminatesAfterOneMinute() async {
        let output = TestOutput()
        let session = preview(output)
        session.receive(frame(1.65, empty: true), now: 1.66)
        XCTAssertTrue(session.waitingForHand)
        XCTAssertEqual(session.plan.analysisFPS, 10)
        session.receive(frame(1.77), now: 1.79)
        XCTAssertFalse(session.waitingForHand)
        XCTAssertEqual(session.plan.analysisFPS, 24)
        for time in stride(from: 2.0, through: 62.0, by: 0.5) {
            session.receive(frame(time, empty: true), now: time)
            session.check(at: time)
        }
        XCTAssertEqual(session.mode, .off)
        XCTAssertEqual(session.plan, .off)
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertNil(session.readings.current)
        XCTAssertTrue(output.commands.isEmpty)
    }

    @MainActor
    func testWatchdogRecoversMissedWindowNotificationsWithoutRestarting() async {
        let session = preview(TestOutput())
        var visible: WindowVisibility = .hidden
        var reads = 0
        session.readVisibility = { reads += 1; return visible }
        session.check(at: 0.52)
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertEqual(session.plan, .off)
        visible = .front
        session.check(at: 1.02)
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(session.mode, .off)

        let control = startControl(TestOutput())
        control.readVisibility = { .hidden }
        control.check(at: 0.93)
        XCTAssertTrue(control.controlling)
        XCTAssertEqual(control.plan.previewFPS, 0)
        control.readVisibility = { .behind }
        control.check(at: 1.03)
        XCTAssertTrue(control.controlling)
        XCTAssertEqual(control.plan.previewFPS, 12)
        control.setHiddenControl(false)
        control.readVisibility = { .hidden }
        control.check(at: 1.13)
        XCTAssertEqual(control.mode, .off)
    }

    @MainActor
    func testCoveringPreviewStopsCaptureAndNeverRestartsByItself() async {
        let session = preview(TestOutput())
        session.setVisibility(.behind)
        XCTAssertEqual(session.plan.analysisFPS, 12)
        session.setVisibility(.hidden)
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
        session.setVisibility(.front)
        session.receive(frame(0.15), now: 0.16)
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
    }

    @MainActor
    func testBriefPreviewGapKeepsImageButSustainedLossClearsItWithoutDroppingControl() async {
        let session = startControl(TestOutput())
        for time in [0.97, 1.05, 1.16] {
            var input = frame(time)
            input.preview = nil
            session.receive(input, now: time)
            XCTAssertEqual(session.viewfinder.frame?.timestamp, time < 1.13 ? 0.88 : nil)
        }
        XCTAssertTrue(session.controlling)
        XCTAssertEqual(session.tracking, .single)
        session.receive(frame(1.20), now: 1.20)
        XCTAssertEqual(session.viewfinder.frame?.timestamp, 1.20)
        session.stop()
    }

    @MainActor
    func testHiddenControlTracksWithoutImagesAndStopsOnPause() async {
        let output = TestOutput()
        let session = startControl(output)
        session.setVisibility(.hidden)
        XCTAssertNil(session.viewfinder.frame)
        let count = output.commands.count
        for t in [0.97, 1.08, 1.20] {
            // Even a preview frame already in flight must be discarded.
            session.receive(frame(t, pinch: t < 1.20), now: t)
        }
        XCTAssertEqual(Array(output.commands.dropFirst(count)), [.click])
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertEqual(session.plan.previewFPS, 0)
        session.setVisibility(.front)
        session.receive(frame(1.25), now: 1.26)
        XCTAssertNotNil(session.viewfinder.frame)
        session.setVisibility(.hidden)
        session.pause()
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(output.stop)
    }

    @MainActor
    func testHiddenControlDisarmsForSafetyEventsAndNeverRestoresAPreview() async {
        for cause in ["permission", "multiple", "gap", "disabled", "temperature", "lost"] {
            let output = TestOutput()
            let session = startControl(output)
            session.setVisibility(.hidden)
            switch cause {
            case "multiple": session.receive(frame(0.95, multiple: true), now: 0.99)
            case "gap": session.receive(frame(1.55), now: 1.56)
            case "disabled": session.setHiddenControl(false)
            case "temperature": session.updateEnergy(.critical)
            case "permission":
                output.isAuthorized = false
                session.check(at: 0.97)
            default:
                for t in stride(from: 1.0, through: 6.2, by: 0.2) {
                    session.receive(frame(t, empty: true), now: t)
                    session.check(at: t)
                }
            }
            XCTAssertEqual(session.mode, .off, cause)
            XCTAssertEqual(session.plan, .off, cause)
            XCTAssertNil(session.viewfinder.frame, cause)
            XCTAssertNil(output.stop, cause)
        }
    }

    @MainActor
    func testChangingProfileOrThermalStateDoesNotArmControl() async {
        let output = TestOutput()
        let session = preview(output)
        session.selectProfile(.responsive)
        XCTAssertEqual(session.plan.analysisFPS, 30)
        session.updateEnergy(.lowPower)
        XCTAssertEqual(session.plan.analysisFPS, 15)
        session.updateEnergy(.hot)
        XCTAssertEqual(session.plan.analysisFPS, 12)
        session.updateEnergy(.critical)
        session.updateEnergy(.normal)
        XCTAssertEqual(session.mode, .off)
        XCTAssertEqual(output.requests, 0)
        XCTAssertTrue(output.commands.isEmpty)
    }

    @MainActor
    func testOnlyPreferencesSurviveANewSession() async throws {
        let name = "StarkTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let output = TestOutput()
        let old = SessionController(driver: output, shortcut: output, preferences: defaults)
        old.selectProfile(.saver)
        old.setHiddenControl(false)
        old.startPreview(at: 0)
        old.receive(frame(0.1), now: 0.1)
        old.toggleControl(now: 0.12)
        XCTAssertTrue(old.controlling)
        old.setVisibility(.hidden)
        XCTAssertEqual(old.mode, .off)
        let new = SessionController(driver: output, shortcut: output, preferences: defaults)
        XCTAssertEqual(new.profile, .saver)
        XCTAssertFalse(new.allowHiddenControl)
        XCTAssertEqual(new.mode, .off)
        XCTAssertNil(new.viewfinder.frame)
    }

    @MainActor
    func testPartialLandmarksCannotKeepHiddenControlArmed() async {
        let output = TestOutput()
        let session = startControl(output)
        session.setVisibility(.hidden)
        let uncertain = HandPose(points: [.indexTip: CGPoint(x: 0.5, y: 0.3)])
        for t in stride(from: 1.0, through: 6.0, by: 0.1) {
            session.receive(CameraFrame(preview: nil, pose: uncertain, multipleHands: false, timestamp: t), now: t)
            session.check(at: t)
        }
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.readings.current)
        XCTAssertEqual(output.commands.count, 1)
    }

    @MainActor
    func testNoPreviewOrMetricsAreRetainedWhileCovered() async {
        let session = startControl(TestOutput())
        for index in 0..<35 {
            let time = 1 + Double(index) / 24
            session.receive(frame(time), now: time + 0.03)
        }
        XCTAssertNotNil(session.readings.current)
        session.setVisibility(.hidden)
        for index in 0..<35 {
            let time = 2.5 + Double(index) / 20
            session.receive(frame(time), now: time + 0.03)
        }
        XCTAssertTrue(session.controlling)
        XCTAssertNil(session.readings.current)
        XCTAssertNil(session.viewfinder.frame)
        session.stop()
    }

    @MainActor
    func testCameraCadencePreservesPointClickDragAndZoomAcrossBudgets() async throws {
        // Feed one 30 Hz timeline through the production scheduler. Neither a
        // reduced frame rate nor an invisible preview should change the actions.
        for profile in PerformanceProfile.allCases {
            for (visibility, limit) in [(WindowVisibility.front, EnergyLimit.normal),
                                        (.hidden, .normal), (.hidden, .hot)] {
                let context = "\(profile) / \(visibility) / \(limit)"
                let output = TestOutput()
                let session = preview(output)
                session.selectProfile(profile)
                session.updateEnergy(limit)
                session.toggleControl(now: 0.11)
                session.setVisibility(visibility)
                var scheduler = FrameScheduler()
                for index in 0..<120 {
                    let time = 0.15 + Double(index) / 30
                    let work = scheduler.work(at: time, plan: session.plan)
                    guard work != .skip else { continue }
                    let click = (32..<39).contains(index)
                    let drag = (54..<73).contains(index)
                    let zoom = index >= 83
                    let closed = click || drag || (zoom && !(96..<106).contains(index))
                    var joints = try XCTUnwrap(frame(time, pinch: closed).pose).points
                    if zoom {
                        for finger in [Joint.middleTip, .ringTip, .littleTip] {
                            joints[finger]?.y = 0.29
                        }
                    }
                    let input = CameraFrame(preview: work == .trackAndDraw ? image : nil,
                                            pose: HandPose(points: joints), multipleHands: false, timestamp: time)
                    session.receive(input, now: time + 0.02)
                    session.check(at: time + 0.02)
                }
                XCTAssertTrue(session.controlling, context)
                let actions = output.commands.filter { command in
                    if case .move = command { return false }
                    return true
                }
                XCTAssertEqual(actions, [.click, .dragStart, .dragEnd, .zoomIn, .zoomOut], context)
                XCTAssertEqual(session.viewfinder.frame == nil, visibility == .hidden, context)
                XCTAssertFalse(output.holding, context)
                session.stop()
            }
        }
    }
}

extension SessionControllerTests {
    private func hand(_ dx: Double = 0, _ dy: Double = 0, pinch: Bool = false) throws -> HandPose {
        let sample = try XCTUnwrap(frame(1, pinch: pinch).pose)
        return HandPose(points: sample.points.mapValues { CGPoint(x: $0.x + dx, y: $0.y + dy) })
    }

    @MainActor
    func testPracticeCannotArmOrAccessTheDesktop() async throws {
        let output = TestOutput()
        let session = startControl(output)
        let count = output.commands.count
        session.navigate(.practice)
        XCTAssertEqual(session.mode, .preview)
        XCTAssertNil(output.stop)
        output.isAuthorized = false
        session.toggleControl(now: 0.92)
        XCTAssertEqual(output.requests, 0)
        let target = PracticeSession.target
        let dx = 0.19 + target.x * 0.62 - 0.5
        let dy = 0.12 + target.y * 0.52 - 0.30
        for i in 0...25 {
            let time = 1 + Double(i) / 24
            let pose = try hand(dx, dy, pinch: (10...15).contains(i))
            session.receive(CameraFrame(preview: image, pose: pose, multipleHands: false, timestamp: time), now: time)
        }
        XCTAssertEqual(session.practice.stage, .drag)
        XCTAssertEqual(output.commands.count, count)
        XCTAssertNil(output.stop)
        session.navigate(.general)
        XCTAssertEqual(session.mode, .off)
    }

    @MainActor
    func testSixPracticeTargetsAndCancellation() async {
        let p = PracticeSession()
        p.accept(.click)
        XCTAssertEqual(p.stage, .aim)
        p.accept(.move(PracticeSession.target))
        p.accept(.click)
        p.accept(.dragStart)
        p.accept(.drag(PracticeSession.goal))
        p.cancelDrag()
        p.accept(.dragEnd)
        XCTAssertEqual(p.stage, .drag)
        p.accept(.move(PracticeSession.target))
        p.accept(.dragStart)
        p.accept(.drag(PracticeSession.goal))
        p.accept(.dragEnd)
        XCTAssertEqual(p.stage, .scroll)
        p.accept(.scroll(dx: 0, dy: 100))
        p.accept(.scroll(dx: 0, dy: 100))
        XCTAssertEqual(p.stage, .zoom)
        p.accept(.zoomIn)
        p.accept(.zoomIn)
        XCTAssertEqual(p.stage, .swipe)
        p.accept(.back)
        XCTAssertEqual(p.stage, .complete)
        p.reset()
        XCTAssertEqual(p.stage, .aim)
    }

    @MainActor
    func testCustomCalibrationIsExplicitPerHandAndRestorable() async throws {
        let name = "Lab.Tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let output = TestOutput()
        let session = SessionController(driver: output, shortcut: output, preferences: defaults)
        session.navigate(.calibration)
        session.startPreview(at: 0)
        session.beginLab(.calibrating)
        let phases = [try hand(-0.18, -0.05), try hand(0.18, 0.22), try hand(pinch: true)]
        for i in 0..<54 {
            let t = Double(i + 1) / 24
            session.receive(CameraFrame(preview: image, pose: phases[i / 18], multipleHands: false, timestamp: t), now: t)
        }
        XCTAssertNil(session.controls.calibration)
        let result = try XCTUnwrap(session.lab.calibration)
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
        session.saveCalibration()
        session.edit { $0.hand = .left }
        XCTAssertNil(session.controls.calibration)
        let newer = SessionController(driver: output, shortcut: output, preferences: defaults)
        XCTAssertEqual(newer.controls.right, result)
        XCTAssertEqual(newer.controls.hand, .left)
        XCTAssertFalse(newer.controlling)
        XCTAssertTrue(output.commands.isEmpty)
    }

    @MainActor
    func testSignEnrollmentAndTestingNeverPostAndControlRequiresNeutral() async throws {
        let output = TestOutput()
        let session = preview(output)
        session.navigate(.signs)
        XCTAssertEqual(session.mode, .off)
        session.startPreview(at: 0.11)
        session.beginLab(.learning)
        func deliver(_ offset: Int, _ count: Int, _ pinch: Bool) {
            for i in offset..<(offset + count) {
                let t = 0.15 + Double(i) / 24
                session.receive(frame(t, pinch: pinch), now: t + 0.012)
            }
        }
        deliver(0, 60, true)
        XCTAssertNotNil(session.lab.draft)
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertTrue(session.controls.signs.isEmpty)
        session.saveSign("Mi señal", action: .system(.playPause))
        XCTAssertEqual(session.controls.signs.count, 1)
        session.startPreview(at: 2.62)
        session.beginLab(.testing)
        deliver(60, 20, true)
        XCTAssertNotNil(session.lab.match)
        session.toggleControl(now: 3.5)
        XCTAssertTrue(output.commands.isEmpty)
        XCTAssertFalse(session.controlling)
        session.navigate(.guide)
        XCTAssertEqual(session.mode, .off)
        session.useSigns(true)
        session.startPreview(at: 3.42)
        session.receive(frame(3.47, pinch: true), now: 3.48)
        session.toggleControl(now: 3.5)
        XCTAssertTrue(session.controlling)
        deliver(80, 44, true)
        XCTAssertTrue(output.commands.isEmpty)
        deliver(124, 15, false)
        deliver(139, 39, true)
        XCTAssertEqual(output.commands, [.system(.playPause)])
        session.stop()
        XCTAssertFalse(session.signMode)
        XCTAssertNil(session.lab.draft)
    }

    @MainActor
    func testPairZoomIsExplicitAndCannotBecomeAOneHandedClick() async throws {
        let output = TestOutput()
        let session = preview(output)
        session.edit { $0.pairZoom = true; $0.layout = LayoutPreset.media.layout }
        session.toggleControl(now: 0.12)
        for i in 0...32 {
            let time = 0.15 + Double(i) / 24
            let half = i >= 26 ? 0.23 : 0.16
            let pair = [try hand(-half, pinch: true), try hand(half, pinch: true)]
            session.receive(CameraFrame(preview: image, pose: nil, multipleHands: true,
                                        timestamp: time, pair: pair), now: time)
        }
        XCTAssertTrue(session.controlling)
        XCTAssertEqual(output.commands, [.zoomIn])
        session.receive(frame(1.54, pinch: true), now: 1.55)
        XCTAssertFalse(session.controlling)
        XCTAssertEqual(output.commands, [.zoomIn])
    }

    @MainActor
    func testAppSwitchDropsPendingClickAndSelectsProfile() async {
        let output = TestOutput()
        let session = preview(output)
        session.edit { $0.apps["org.example.deck"] = AppProfile(name: "Slides", preset: .presentation) }
        session.toggleControl(now: 0.12)
        for i in 0..<25 {
            let t = 0.15 + Double(i) / 24
            session.receive(frame(t, pinch: i >= 20), now: t)
        }
        session.changeTarget("org.example.deck", at: 1.16)
        XCTAssertEqual(session.activeProfile?.preset, .presentation)
        for i in 0..<26 {
            let t = 1.20 + Double(i) / 24
            session.receive(frame(t, pinch: (16...20).contains(i)), now: t)
        }
        XCTAssertFalse(output.commands.contains(.click))
        XCTAssertEqual(output.commands.filter { $0 == .system(.nextSlide) }.count, 1)
        session.changeTarget(nil, at: 2.30)
        XCTAssertNil(session.activeProfile)
    }

    @MainActor
    func testNTSCFramesThroughThermalBudgetDoNotLoseA345msPinch() {
        let plan = CapturePlan.resolve(profile: .balanced, visibility: .front, controlling: true,
                                       allowHiddenControl: true, waitingForHand: false, limit: .hot)
        var scheduler = FrameScheduler()
        var engine = GestureEngine()
        var actions: [Command] = []
        for index in 0...22 {
            let time = Double(index) * 1001 / 30000
            guard scheduler.work(at: time, plan: plan) != .skip else { continue }
            let pinch = (time >= 5 * 1001.0 / 30000 && time < 5 * 1001.0 / 30000 + 0.345)
            for action in engine.update(frame(time, pinch: pinch).pose, at: time) {
                if case .move = action { continue }
                actions.append(action)
            }
        }
        XCTAssertEqual(actions, [.click])
    }

    @MainActor
    func testRealDriverCountsRapidPinchesOnlyWhileTheTargetAndTrackingStayValid() async {
        for transition in ["none", "loss", "incomplete", "app", "pause"] {
            var states = [Int64]()
            var tick = 0.0
            let driver = MacEventDriver(authorized: { true },
                                        display: { CGRect(x: 0, y: 0, width: 100, height: 100) },
                                        pointer: { CGPoint(x: 50, y: 30) }, now: { tick }, post: { event in
                if event.type == .leftMouseDown {
                    states.append(event.getIntegerValueField(.mouseEventClickState))
                }
            })
            let session = SessionController(driver: driver, shortcut: TestOutput())
            session.startPreview(at: 0)
            session.receive(frame(0.10), now: 0.10)
            session.toggleControl(now: 0.12)
            for index in 0..<90 {
                let time = 0.15 + Double(index) / 30
                if index == 32 {
                    tick = NSEvent.doubleClickInterval / 2
                    if transition == "app" { session.changeTarget("org.example.target", at: time) }
                    if transition == "pause" {
                        session.pause()
                        session.toggleControl(now: time)
                    }
                }
                let second = transition == "none" ? 33 : (transition == "loss" || transition == "incomplete" ? 39 : 63)
                let pinch = (26..<30).contains(index) || (second..<second + 4).contains(index)
                if index == 32 && transition == "incomplete" {
                    session.receive(CameraFrame(preview: nil, pose: HandPose(points: [.indexTip: .zero]),
                                                multipleHands: false, timestamp: time), now: time)
                    continue
                }
                session.receive(frame(time, pinch: pinch, empty: index == 32 && transition == "loss"), now: time)
            }
            XCTAssertEqual(states, transition == "none" ? [1, 2] : [1, 1], transition)
            session.stop()
        }
    }

    @MainActor
    func testUnsupportedNavigationPausesWithoutPostingKeysOrRequestingPermission() async {
        var events: [CGEventType] = []
        let shortcut = TestOutput()
        let driver = MacEventDriver(authorized: { true },
                                    display: { CGRect(x: 0, y: 0, width: 100, height: 100) },
                                    frontmost: { "com.apple.TextEdit" },
                                    lookup: { _ in (39, [.maskCommand, .maskShift]) },
                                    post: { events.append($0.type) })
        let session = SessionController(driver: driver, shortcut: shortcut)
        session.edit { $0.layout.tap = .back }
        session.startPreview(at: 0)
        session.receive(frame(0.10), now: 0.10)
        session.toggleControl(now: 0.12)
        XCTAssertTrue(session.controlling)
        for index in 0...30 {
            let time = 0.15 + Double(index) / 30
            session.receive(frame(time, pinch: (26..<30).contains(index)), now: time)
        }
        XCTAssertEqual(events, [.mouseMoved])
        XCTAssertEqual(session.mode, .preview)
        XCTAssertTrue(session.notice?.contains("atajo compatible") == true)
        XCTAssertNil(session.settings)
        XCTAssertNil(shortcut.stop)
    }

    @MainActor
    func testCustomClicksArePreviewOnlyUntilArmedAndRemainMappable() async throws {
        for mapping: MappedAction in [.doubleClick, .rightClick] {
            let output = TestOutput()
            let session = preview(output)
            session.edit { $0.layout.tap = mapping }
            XCTAssertTrue(MappedAction.choices.contains(mapping))
            XCTAssertEqual(Guide.click.title(for: session.controls.layout), mapping.title)
            XCTAssertEqual(try JSONDecoder().decode(MappedAction.self, from: JSONEncoder().encode(mapping)), mapping)
            for i in 0..<65 {
                let t = 0.15 + Double(i) / 30
                session.receive(frame(t, pinch: (6...10).contains(i) || (49...55).contains(i)), now: t)
                if i == 15 {
                    XCTAssertEqual(session.feedback, mapping.title)
                    XCTAssertTrue(output.commands.isEmpty)
                    session.toggleControl(now: t)
                }
            }
            let expected = try XCTUnwrap(mapping.command)
            XCTAssertEqual(output.commands.filter { $0 == expected }, [expected])
            XCTAssertFalse(output.commands.contains(.click))
            session.stop()
        }
    }

    @MainActor
    func testRemappingThePinchPreventsLongPressAndDragOutput() async {
        for action: MappedAction in [.disabled, .doubleClick, .rightClick, .system(.nextSlide)] {
            let output = TestOutput()
            let session = preview(output)
            session.edit { $0.layout.tap = action }
            session.toggleControl(now: 0.12)
            for i in 0..<54 {
                let time = 0.15 + Double(i) / 24
                session.receive(frame(time, pinch: (21...41).contains(i)), now: time + 0.01)
            }
            XCTAssertTrue(session.controlling)
            XCTAssertFalse(output.holding)
            XCTAssertTrue(output.commands.allSatisfy {
                if case .move = $0 { return true }
                return false
            })
            XCTAssertFalse(output.commands.isEmpty)
        }
    }

    @MainActor
    func testPairDuringDragReleasesAndCannotRunInTheLab() async throws {
        let output = TestOutput()
        let session = preview(output)
        session.edit { $0.pairZoom = true }
        session.toggleControl(now: 0.12)
        for i in 0...33 {
            let time = 0.15 + Double(i) / 24
            session.receive(frame(time, pinch: i >= 20), now: time)
        }
        XCTAssertTrue(output.holding)
        let pair = [try hand(-0.16, pinch: true), try hand(0.16, pinch: true)]
        session.receive(CameraFrame(preview: image, pose: nil, multipleHands: true, timestamp: 1.58, pair: pair), now: 1.59)
        XCTAssertEqual(session.mode, .preview)
        XCTAssertEqual(output.commands.last, .dragEnd)
        XCTAssertFalse(output.holding)
        let previous = output.commands
        session.navigate(.practice)
        session.toggleControl(now: 1.60)
        for i in 0...22 {
            let time = 1.64 + Double(i) / 24
            let half = i < 16 ? 0.16 : 0.22
            let samples = [try hand(-half, pinch: true), try hand(half, pinch: true)]
            session.receive(CameraFrame(preview: image, pose: nil, multipleHands: true, timestamp: time, pair: samples), now: time)
        }
        XCTAssertEqual(session.gesture, .zooming)
        XCTAssertEqual(output.commands, previous)
        XCTAssertNil(output.stop)
    }

    @MainActor
    func testLearningTimeoutDiscardsSamplesAndStopsPreview() async {
        let output = TestOutput()
        let session = SessionController(driver: output, shortcut: output)
        session.navigate(.signs)
        session.startPreview(at: 0)
        session.beginLab(.learning)
        for i in 1...470 {
            let t = Double(i) / 10
            session.receive(frame(t, empty: true), now: t)
            session.check(at: t)
        }
        XCTAssertEqual(session.mode, .off)
        XCTAssertEqual(session.lab.activity, .idle)
        XCTAssertNil(session.viewfinder.frame)
        XCTAssertNil(session.lab.draft)
        XCTAssertNotNil(session.lab.message)
        XCTAssertTrue(session.controls.signs.isEmpty)
        XCTAssertTrue(output.commands.isEmpty)
    }

    @MainActor
    func testDisconnectAndInactivityDisarmAndHideTheBadge() async {
        let output = TestOutput()
        let session = preview(output)
        var titles = [String?]()
        session.badge = { title, _ in titles.append(title) }
        session.edit { $0.showBadge = true }
        session.selectDisplay(37)
        session.toggleControl(now: 0.11)
        for i in 0...25 {
            let t = 0.15 + Double(i) / 24
            session.receive(frame(t), now: t)
        }
        XCTAssertTrue(titles.contains { $0 != nil })
        session.screensChanged([1])
        XCTAssertNil(session.selectedDisplay)
        XCTAssertFalse(session.controlling)
        XCTAssertTrue(titles.last! == nil)
        session.toggleControl(now: 1.22)
        for i in 0...620 {
            let t = 1.25 + Double(i) / 10
            session.receive(frame(t), now: t)
            session.check(at: t)
        }
        XCTAssertFalse(session.controlling)
        XCTAssertEqual(session.mode, .preview)
    }
}
