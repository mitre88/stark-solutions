import AppKit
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

    func releaseDrag() {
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
    private let image = CGContext(
        data: nil, width: 16, height: 9, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!.makeImage()!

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
        return CameraFrame(image: image, pose: empty ? nil : pose, multipleHands: multiple, timestamp: time)
    }

    @MainActor
    private func preview(_ output: TestOutput) -> SessionController {
        let session = SessionController(driver: output, shortcut: output)
        session.startPreview(at: 0)
        session.receive(frame(0.1), now: 0.11)
        return session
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
        for event in ["timeout", "multiple", "pause", "shortcut", "permission", "empty"] {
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
            case "shortcut": output.stop?()
            case "permission":
                output.isAuthorized = false
                session.check(at: 1.40)
            default: session.receive(frame(1.40, empty: true), now: 1.41)
            }
            XCTAssertFalse(output.holding, event)
            if event != "empty" { XCTAssertFalse(session.controlling, event) }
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
        XCTAssertNil(session.metrics)
        XCTAssertTrue(output.commands.isEmpty)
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
            session.receive(CameraFrame(image: nil, pose: uncertain, multipleHands: false, timestamp: t), now: t)
            session.check(at: t)
        }
        XCTAssertEqual(session.mode, .off)
        XCTAssertNil(session.metrics)
        XCTAssertEqual(output.commands.count, 1)
    }

    @MainActor
    func testNoPreviewOrMetricsAreRetainedWhileCovered() async {
        let session = startControl(TestOutput())
        for index in 0..<35 {
            let time = 1 + Double(index) / 24
            session.receive(frame(time), now: time + 0.03)
        }
        XCTAssertNotNil(session.metrics)
        session.setVisibility(.hidden)
        for index in 0..<35 {
            let time = 2.5 + Double(index) / 20
            session.receive(frame(time), now: time + 0.03)
        }
        XCTAssertTrue(session.controlling)
        XCTAssertNil(session.metrics)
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
                    let input = CameraFrame(image: work == .trackAndDraw ? image : nil,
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
