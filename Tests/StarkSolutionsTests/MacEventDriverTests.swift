import AppKit
import Carbon.HIToolbox
import StarkCore
import XCTest
@testable import StarkSolutions

final class MacEventDriverTests: XCTestCase {
    @MainActor
    func testPointerUsesTopLeftCoordinatesAndClampsToMainDisplay() async {
        var events: [CGEvent] = []
        let driver = MacEventDriver(
            authorized: { true }, display: { CGRect(x: -50, y: 20, width: 101, height: 201) },
            post: { events.append($0) }
        )
        XCTAssertTrue(driver.send(.move(CGPoint(x: 0.5, y: 0.25))))
        XCTAssertTrue(driver.send(.move(CGPoint(x: -1, y: 2))))
        XCTAssertFalse(driver.send(.move(CGPoint(x: CGFloat.nan, y: 0))))
        XCTAssertEqual(events.map(\.type), [.mouseMoved, .mouseMoved])
        XCTAssertEqual(events.map(\.location), [CGPoint(x: 0, y: 70), CGPoint(x: -50, y: 220)])
    }

    @MainActor
    func testClickIsBalancedAtTheCurrentPointer() async {
        var events: [CGEvent] = []
        let position = CGPoint(x: 320, y: 240)
        let driver = MacEventDriver(authorized: { true }, pointer: { position }, post: { events.append($0) })
        XCTAssertTrue(driver.send(.click))
        driver.resetInput()
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
        XCTAssertEqual(events.map(\.location), [position, position])
        XCTAssertEqual(events.map { $0.getIntegerValueField(.mouseEventClickState) }, [1, 1])
    }

    @MainActor
    func testRevocationOnlyAttemptsOneCleanupAtLastDragPosition() async {
        var allowed = false
        var events: [CGEvent] = []
        let driver = MacEventDriver(
            authorized: { allowed }, display: { CGRect(x: 0, y: 0, width: 401, height: 301) },
            pointer: { .zero }, post: { events.append($0) }
        )
        XCTAssertFalse(driver.send(.click))
        XCTAssertFalse(driver.send(.zoomIn))
        XCTAssertTrue(events.isEmpty)
        allowed = true
        XCTAssertFalse(driver.send(.drag(.zero)))
        XCTAssertTrue(driver.send(.dragStart))
        XCTAssertTrue(driver.send(.drag(CGPoint(x: 0.5, y: 1))))
        allowed = false
        XCTAssertFalse(driver.send(.move(.zero)))
        driver.resetInput()
        XCTAssertFalse(driver.send(.dragEnd))
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        XCTAssertEqual(events.last?.location, CGPoint(x: 200, y: 300))
    }

    @MainActor
    func testPixelScrollPreservesAxesAndReleasesActiveDrag() async throws {
        var events: [CGEvent] = []
        let driver = MacEventDriver(authorized: { true }, pointer: { .zero }, post: { events.append($0) })
        XCTAssertTrue(driver.send(.dragStart))
        XCTAssertTrue(driver.send(.scroll(dx: -23, dy: 11)))
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp, .scrollWheel])
        let wheel = try XCTUnwrap(events.last)
        XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), 11)
        XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), -23)
        XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventIsContinuous), 1)
    }

    @MainActor
    func testShortcutsAreBalancedAndMatchTheActiveLayout() async throws {
        var events: [CGEvent] = []
        let driver = MacEventDriver(authorized: { true }, frontmost: { "com.apple.finder" }, post: { events.append($0) })
        for (command, expected) in [(StarkCore.Command.zoomIn, "=+"), (.zoomOut, "-"), (.back, "["), (.forward, "]")] {
            events.removeAll()
            guard driver.send(command) else {
                // Layouts with no matching key must never post a guessed shortcut.
                XCTAssertTrue(events.isEmpty)
                continue
            }
            XCTAssertEqual(events.map(\.type), [.keyDown, .keyUp])
            let down = try XCTUnwrap(events.first)
            let up = try XCTUnwrap(events.last)
            XCTAssertTrue(down.flags.contains(.maskCommand))
            XCTAssertEqual(down.flags, up.flags)
            XCTAssertEqual(down.getIntegerValueField(.keyboardEventKeycode), up.getIntegerValueField(.keyboardEventKeycode))
            let event = try XCTUnwrap(NSEvent(cgEvent: down))
            let value = try XCTUnwrap(event.characters(byApplyingModifiers: event.modifierFlags))
            XCTAssertTrue(expected.contains(value))
        }
    }

    @MainActor
    func testNavigationFallbackOnlyForModifiedBracketsInBrowsers() async {
        var events = [CGEvent]()
        var target = "com.apple.Safari"
        var flags: CGEventFlags = [.maskCommand, .maskShift]
        let driver = MacEventDriver(authorized: { true }, frontmost: { target }, lookup: {
            switch $0 {
            case "[": return (39, flags)
            case "]": return (42, flags)
            case "=+": return (30, flags)
            default: return nil
            }
        }, post: { events.append($0) })
        func check(_ command: Command, key: Int, modifiers: CGEventFlags) {
            events.removeAll()
            XCTAssertTrue(driver.send(command))
            XCTAssertEqual(events.map(\.type), [.keyDown, .keyUp])
            XCTAssertEqual(events.map(\.flags), [modifiers, modifiers])
            XCTAssertEqual(events.map { $0.getIntegerValueField(.keyboardEventKeycode) }, [Int64(key), Int64(key)])
        }
        check(.back, key: kVK_LeftArrow, modifiers: .maskCommand)
        flags = [.maskCommand, .maskAlternate]
        target = "com.google.Chrome"
        check(.forward, key: kVK_RightArrow, modifiers: .maskCommand)
        check(.zoomIn, key: 30, modifiers: flags)
        for app in ["com.apple.finder", "com.apple.dt.Xcode", "org.example.unknown"] {
            target = app
            events.removeAll()
            XCTAssertFalse(driver.send(.back))
            XCTAssertTrue(events.isEmpty)
        }
        flags = .maskCommand
        target = "com.apple.Safari"
        check(.forward, key: 42, modifiers: flags)
        events.removeAll()
        XCTAssertFalse(driver.send(.zoomOut))
        XCTAssertTrue(events.isEmpty)
    }

    @MainActor
    func testClickSeriesRespectsTimeDistanceAndInputBoundaries() async {
        var time = 1.0, position = CGPoint(x: 100, y: 60)
        var events = [CGEvent]()
        let driver = MacEventDriver(authorized: { true }, display: { CGRect(x: 0, y: 0, width: 500, height: 500) },
                                    pointer: { position }, now: { time }, post: { events.append($0) })
        func click(_ count: Int64) {
            events.removeAll()
            XCTAssertTrue(driver.send(.click))
            XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
            XCTAssertEqual(events.map { $0.getIntegerValueField(.mouseEventClickState) }, [count, count])
            time += NSEvent.doubleClickInterval / 2
        }
        click(1)
        position.x += 3
        click(2)
        click(3)
        click(1)
        time += NSEvent.doubleClickInterval
        click(1)
        position.x += 16
        click(1)
        driver.resetInput()
        click(1)
        XCTAssertTrue(driver.send(.move(.zero)))
        click(1)
        XCTAssertTrue(driver.send(.scroll(dx: 0, dy: 4)))
        click(1)
        XCTAssertTrue(driver.send(.dragStart))
        XCTAssertTrue(driver.send(.dragEnd))
        click(1)
        time = 0
        click(1)
    }

    @MainActor
    func testExplicitClicksAreBalancedAndStopOnRevocation() async {
        var events = [CGEvent]()
        var allowed = true, revoke = false
        let position = CGPoint(x: 24, y: 56)
        let driver = MacEventDriver(authorized: { allowed }, pointer: { position }, post: {
            events.append($0)
            if revoke { allowed = false }
        })
        XCTAssertTrue(driver.send(.doubleClick))
        XCTAssertTrue(driver.send(.rightClick))
        XCTAssertTrue(driver.send(.click))
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp,
                                           .rightMouseDown, .rightMouseUp, .leftMouseDown, .leftMouseUp])
        XCTAssertEqual(events.map { $0.getIntegerValueField(.mouseEventClickState) }, [1, 1, 2, 2, 1, 1, 1, 1])
        XCTAssertEqual(events.map { $0.getIntegerValueField(.mouseEventButtonNumber) }, [0, 0, 0, 0, 1, 1, 0, 0])
        XCTAssertTrue(events.allSatisfy { $0.location == position && $0.flags.isEmpty })
        events.removeAll()
        revoke = true
        XCTAssertFalse(driver.send(.doubleClick))
        XCTAssertFalse(driver.send(.rightClick))
        driver.resetInput()
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
    }
}

extension MacEventDriverTests {
    @MainActor
    func testSystemActionsAreBalancedAndBlockedWithoutPermission() async throws {
        var allowed = false
        var events = [CGEvent]()
        let driver = MacEventDriver(authorized: { allowed }, post: { events.append($0) })
        for action in SystemAction.allCases {
            XCTAssertFalse(driver.send(.system(action)))
        }
        XCTAssertTrue(events.isEmpty)
        allowed = true
        let auxiliary: [SystemAction: Int] = [
            .volumeUp: 0, .volumeDown: 1, .brightnessUp: 2, .brightnessDown: 3,
            .mute: 7, .playPause: 16, .nextTrack: 17, .previousTrack: 18
        ]
        for action in SystemAction.allCases {
            events.removeAll()
            XCTAssertTrue(driver.send(.system(action)), action.rawValue)
            XCTAssertEqual(events.count, 2, action.rawValue)
            if let code = auxiliary[action] {
                let down = try XCTUnwrap(events.first.flatMap { NSEvent(cgEvent: $0) })
                let up = try XCTUnwrap(events.last.flatMap { NSEvent(cgEvent: $0) })
                XCTAssertEqual(down.type, .systemDefined)
                XCTAssertEqual(up.type, .systemDefined)
                XCTAssertEqual(down.subtype.rawValue, 8)
                XCTAssertEqual(down.data1, (code << 16) | 0xA00)
                XCTAssertEqual(up.data1, (code << 16) | 0xB00)
            } else {
                XCTAssertEqual(events.map(\.type), [.keyDown, .keyUp])
                let down = try XCTUnwrap(events.first)
                let up = try XCTUnwrap(events.last)
                XCTAssertEqual(down.flags, up.flags)
                XCTAssertEqual(down.getIntegerValueField(.keyboardEventKeycode),
                               up.getIntegerValueField(.keyboardEventKeycode))
                if action == .missionControl { XCTAssertTrue(down.flags.contains(.maskControl)) }
                if action == .previousApp { XCTAssertTrue(down.flags.contains([.maskCommand, .maskShift])) }
            }
        }
    }
}
