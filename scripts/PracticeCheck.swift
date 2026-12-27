import AppKit
import SwiftUI
import StarkCore

/// Exercise the real SwiftUI recognizers without granting access to the Mac.
/// No global input posting, camera controls or standard preferences are used.
@MainActor
private final class LocalOnly: EventOutput, StopShortcut {
    var isAuthorized = false
    func requestAccess() { fatalError("Unexpected permission request") }
    func send(_ command: Command) -> Bool { fatalError("Unexpected event in practice") }
    func releaseDrag() {}
    func install(_ action: @escaping () -> Void) -> Bool { fatalError("Unexpected global shortcut") }
    func uninstall() {}
}

@main
struct PracticeCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await exercise() }
        app.run()
    }

    @MainActor private static func exercise() async {
        let sink = LocalOnly()
        let session = SessionController(driver: sink, shortcut: sink)
        let board = session.practice
        session.navigate(.practice)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 516),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .none
        window.center()
        let panel = NSHostingView(rootView: PracticeBoard(practice: board, session: session)
            .frame(width: 720, height: 516))
        window.contentView = panel
        window.orderFrontRegardless()

        func settle() async {
            try? await Task.sleep(for: .milliseconds(120))
            panel.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        await settle()
        var number = 0
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            number += 1
            guard let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: number, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ) else { fatalError("Could not create a local test event") }
            window.sendEvent(event)
        }
        func stroke(_ x: CGFloat, _ y: CGFloat, _ tx: CGFloat, _ ty: CGFloat) async {
            mouse(.leftMouseDown, x, y)
            if x != tx || y != ty {
                for i in 1...12 {
                    let u = CGFloat(i) / 12
                    mouse(.leftMouseDragged, x + (tx - x) * u, y + (ty - y) * u)
                    try? await Task.sleep(for: .milliseconds(14))
                }
            }
            mouse(.leftMouseUp, tx, ty)
            await settle()
        }

        // Coordinates are local to this fixed-size window. AppKit uses a
        // bottom-left origin. The exercise field is centered at about y=272.
        board.reset()
        let x = 720 * PracticeSession.target.x
        let goal = 720 * PracticeSession.goal.x
        let y = CGFloat(272)
        mouse(.mouseMoved, x, y)
        await settle()
        if board.stage == .aim { await stroke(x, y, x, y) }
        var checks = [("Aim", board.stage == .click)]
        await stroke(x, y, x, y)
        checks.append(("Click", board.stage == .drag))
        await stroke(x, y, x + 85, y)
        checks.append(("Miss and release", board.stage == .drag && board.missed && !board.holding))
        await stroke(x, y, goal, y)
        checks.append(("Drag", board.stage == .scroll))
        await stroke(300, y, 300, y + 94)
        checks.append(("Scroll", board.stage == .zoom))
        await stroke(360, y, 360, y)
        await stroke(360, y, 360, y)
        checks.append(("Zoom", board.stage == .swipe))
        await stroke(278, y, 422, y)
        checks.append(("Swipe", board.stage == .complete))
        checks.append(("Camera stayed off", session.mode == .off))
        for (name, passed) in checks { print("\(name) · \(passed ? "PASS" : "FAIL")") }
        window.close()
        exit(checks.allSatisfy { $0.1 } ? 0 : 1)
    }
}
