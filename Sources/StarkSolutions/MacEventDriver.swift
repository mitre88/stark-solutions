import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit.hidsystem
import StarkCore

/// The only boundary that posts input. Tests replace the sink and system queries.
@MainActor
final class MacEventDriver {
    private let authorized: () -> Bool
    private let display: () -> CGRect
    private let pointer: () -> CGPoint?
    private let post: (CGEvent) -> Void
    private var pendingRelease: CGEvent?
    var selectedDisplay: CGDirectDisplayID?

    init(
        authorized: @escaping () -> Bool = { AXIsProcessTrusted() && CGPreflightPostEventAccess() },
        display: @escaping () -> CGRect = { CGDisplayBounds(CGMainDisplayID()) },
        pointer: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location },
        post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.authorized = authorized
        self.display = display
        self.pointer = pointer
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
            releaseDrag()
            return false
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
                return false
            }
            post(event)
        case .click, .dragStart:
            // Never press unless we can also release, even if tracking is lost.
            guard let position = pointer(), let down = mouse(.leftMouseDown, at: position),
                  let up = mouse(.leftMouseUp, at: position) else { return false }
            pendingRelease = up
            post(down)
            if command == .click { releaseDrag() }
        case .scroll(let dx, let dy):
            guard let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(clamping: dy), wheel2: Int32(clamping: dx), wheel3: 0
            ) else { return false }
            event.flags = []
            post(event)
        case .zoomIn: return shortcut("=+")
        case .zoomOut: return shortcut("-")
        case .back: return shortcut("[")
        case .forward: return shortcut("]")
        case .system(let action): return sendSystem(action)
        }
        return true
    }

    /// Best effort on permission loss. macOS may block a final mouse-up.
    func releaseDrag() {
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
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = []
        if type == .leftMouseDown || type == .leftMouseUp {
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
        }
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

    // Resolve the current layout each time. For example, "+" can be unshifted
    // on Spanish keyboards. Never guess US key codes for an unknown layout.
    private func shortcut(_ symbols: String) -> Bool {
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
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
                    return false
                }
                let flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
                down.flags = flags
                up.flags = flags
                post(down)
                post(up)
                return true
            }
        }
        return false
    }
}
