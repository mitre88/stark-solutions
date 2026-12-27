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
}
