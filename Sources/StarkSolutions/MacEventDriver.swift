import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit.hidsystem
import StarkCore

/// The only boundary that posts input. Tests replace the sink and system queries.
@MainActor
final class MacEventDriver {
    typealias Shortcut = (key: Int, flags: CGEventFlags)
    private let authorized: () -> Bool
    private let display: () -> CGRect
    private let pointer: () -> CGPoint?
    private let now: () -> TimeInterval
    private let frontmost: () -> String?
    private let lookup: (String) -> Shortcut?
    private let post: (CGEvent) -> Void
    private var pendingRelease: CGEvent?
    private var lastClick: (time: TimeInterval, point: CGPoint, count: Int64)?
    private static let clickRadius: CGFloat = 14
    var selectedDisplay: CGDirectDisplayID?

    init(
        authorized: @escaping () -> Bool = { AXIsProcessTrusted() && CGPreflightPostEventAccess() },
        display: @escaping () -> CGRect = { CGDisplayBounds(CGMainDisplayID()) },
        pointer: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        frontmost: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
        lookup: ((String) -> Shortcut?)? = nil,
        post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.authorized = authorized
        self.display = display
        self.pointer = pointer
        self.now = now
        self.frontmost = frontmost
        self.lookup = lookup ?? Self.shortcut
        self.post = post
    }

    var isAuthorized: Bool { authorized() }

    func requestAccess() {
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        } else if !CGPreflightPostEventAccess() {
            _ = CGRequestPostEventAccess()
        }
    }

    /// Success means events were submitted. The target app can still ignore them.
    @discardableResult
    func send(_ command: Command) -> Bool {
        guard isAuthorized else {
            resetInput()
            return false
        }
        switch command {
        case .move, .click: break
        default: lastClick = nil
        }
        if command == .dragStart, pendingRelease != nil { return true }
        if case .drag(let point) = command {
            guard let release = pendingRelease, let position = screenPosition(point),
                  let event = mouse(.leftMouseDragged, at: position) else {
                releaseDrag()
                return false
            }
            release.location = position
            post(event)
            return true
        }

        releaseDrag()
        switch command {
        case .drag, .dragEnd:
            return true
        case .move(let point):
            guard let position = screenPosition(point), let event = mouse(.mouseMoved, at: position) else {
                lastClick = nil
                return false
            }
            if let last = lastClick, !near(last.point, position) { lastClick = nil }
            post(event)
        case .click, .doubleClick, .rightClick, .dragStart:
            return press(command)
        case .scroll(let dx, let dy):
            guard let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(clamping: dy), wheel2: Int32(clamping: dx), wheel3: 0
            ) else { return false }
            event.flags = []
            post(event)
        case .zoomIn: return sendShortcut("=+")
        case .zoomOut: return sendShortcut("-")
        case .back: return sendShortcut("[", historyArrow: kVK_LeftArrow)
        case .forward: return sendShortcut("]", historyArrow: kVK_RightArrow)
        case .system(let action): return sendSystem(action)
        }
        return true
    }

    func resetInput() {
        lastClick = nil
        releaseDrag()
    }

    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= Self.clickRadius
    }

    private func press(_ command: Command) -> Bool {
        let previous = lastClick
        lastClick = nil
        guard let position = pointer(), position.x.isFinite, position.y.isFinite else { return false }
        let time = now()
        var count: Int64 = 1
        if command == .click, let previous, previous.count < 3,
           (0...NSEvent.doubleClickInterval).contains(time - previous.time), near(previous.point, position) {
            count = previous.count + 1
        }
        let secondary = command == .rightClick
        func pair(_ state: Int64) -> (down: CGEvent, up: CGEvent)? {
            guard let down = mouse(secondary ? .rightMouseDown : .leftMouseDown, at: position),
                  let up = mouse(secondary ? .rightMouseUp : .leftMouseUp, at: position) else { return nil }
            down.setIntegerValueField(.mouseEventClickState, value: state)
            up.setIntegerValueField(.mouseEventClickState, value: state)
            return (down, up)
        }
        // Construct every release before posting a press, including the second click.
        guard let first = pair(count) else { return false }
        let second = command == .doubleClick ? pair(2) : nil
        guard command != .doubleClick || second != nil else { return false }
        pendingRelease = first.up
        post(first.down)
        if command == .dragStart { return true }
        releaseDrag()
        if let second {
            guard isAuthorized else { return false }
            second.down.timestamp = DispatchTime.now().uptimeNanoseconds
            pendingRelease = second.up
            post(second.down)
            releaseDrag()
        } else if command == .click {
            lastClick = (time, position, count)
        }
        return true
    }

    /// Best effort on permission loss. macOS may block a final mouse-up.
    private func releaseDrag() {
        guard let release = pendingRelease else { return }
        pendingRelease = nil
        release.timestamp = DispatchTime.now().uptimeNanoseconds
        post(release)
    }

    private func screenPosition(_ point: CGPoint) -> CGPoint? {
        let bounds: CGRect
        if let id = selectedDisplay {
            guard CGDisplayIsOnline(id) != 0 else { return nil }
            bounds = CGDisplayBounds(id)
        } else { bounds = display() }
        guard point.x.isFinite, point.y.isFinite, !bounds.isEmpty else { return nil }
        return CGPoint(
            x: bounds.minX + min(1, max(0, point.x)) * (bounds.width - 1),
            y: bounds.minY + min(1, max(0, point.y)) * (bounds.height - 1)
        )
    }

    private func mouse(_ type: CGEventType, at point: CGPoint) -> CGEvent? {
        let right = type == .rightMouseDown || type == .rightMouseUp
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                            mouseButton: right ? .right : .left)
        event?.flags = []
        return event
    }

    private func sendSystem(_ action: SystemAction) -> Bool {
        switch action {
        case .missionControl: return chord(kVK_UpArrow, .maskControl)
        case .previousSpace: return chord(kVK_LeftArrow, .maskControl)
        case .nextSpace: return chord(kVK_RightArrow, .maskControl)
        case .nextApp: return chord(kVK_Tab, .maskCommand)
        case .previousApp: return chord(kVK_Tab, [.maskCommand, .maskShift])
        case .previousSlide: return chord(kVK_LeftArrow, [])
        case .nextSlide: return chord(kVK_RightArrow, [])
        case .playPause: return mediaKey(NX_KEYTYPE_PLAY)
        case .nextTrack: return mediaKey(NX_KEYTYPE_NEXT)
        case .previousTrack: return mediaKey(NX_KEYTYPE_PREVIOUS)
        case .volumeUp: return mediaKey(NX_KEYTYPE_SOUND_UP)
        case .volumeDown: return mediaKey(NX_KEYTYPE_SOUND_DOWN)
        case .mute: return mediaKey(NX_KEYTYPE_MUTE)
        case .brightnessDown: return mediaKey(NX_KEYTYPE_BRIGHTNESS_DOWN)
        case .brightnessUp: return mediaKey(NX_KEYTYPE_BRIGHTNESS_UP)
        }
    }

    private func chord(_ key: Int, _ flags: CGEventFlags) -> Bool {
        let code = CGKeyCode(key)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        post(down)
        post(up)
        return true
    }

    /// Auxiliary keys are best effort. Some keyboards, displays and players
    /// ignore these events. Construct both events before sending either one.
    private func mediaKey(_ code: Int32) -> Bool {
        func event(_ state: Int) -> CGEvent? {
            let data = (Int(code) << 16) | (state << 8)
            return NSEvent.otherEvent(with: .systemDefined, location: .zero,
                modifierFlags: .init(rawValue: UInt(state << 8)),
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS), data1: data, data2: -1)?.cgEvent
        }
        guard let down = event(0xA), let up = event(0xB) else { return false }
        post(down)
        post(up)
        return true
    }

    private func sendShortcut(_ symbols: String, historyArrow: Int? = nil) -> Bool {
        guard let shortcut = lookup(symbols) else { return false }
        // Modified brackets may select tabs. Command-arrows are a browser
        // fallback only, since they also move the insertion point in editors.
        if let historyArrow, shortcut.flags != .maskCommand {
            switch frontmost() {
            case "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome",
                 "com.google.Chrome.canary", "com.google.Chrome.beta", "org.chromium.Chromium",
                 "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox", "company.thebrowser.Browser":
                return chord(historyArrow, .maskCommand)
            // An editor might bind modified brackets to edits. Don't send
            // those chords, or guess the target's history keys.
            default: return false
            }
        }
        return chord(shortcut.key, shortcut.flags)
    }

    // Resolve the current layout each time. For example, "+" can be unshifted
    // on Spanish keyboards. Never guess US key codes for an unknown layout.
    private static func shortcut(_ symbols: String) -> Shortcut? {
        let combinations: [NSEvent.ModifierFlags] = [.command, [.command, .shift], [.command, .option]]
        for modifiers in combinations {
            for code in CGKeyCode(0)...50 {
                let key = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                    isARepeat: false, keyCode: code
                )
                guard let value = key?.characters(byApplyingModifiers: modifiers),
                      value.count == 1, symbols.contains(value) else { continue }
                return (Int(code), CGEventFlags(rawValue: UInt64(modifiers.rawValue)))
            }
        }
        return nil
    }
}
