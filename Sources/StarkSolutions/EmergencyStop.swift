import Carbon
import Foundation

/// Register one chord only while controlling the Mac. No event tap or key logging.
@MainActor
final class EmergencyStop {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var onStop: (() -> Void)?

    func install(_ action: @escaping () -> Void) -> Bool {
        uninstall()
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            guard GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier
            ) == noErr, identifier.signature == 0x5354524B, identifier.id == 1 else {
                return OSStatus(eventNotHandledErr)
            }
            let stop = Unmanaged<EmergencyStop>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { stop.onStop?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return false }

        let identifier = EventHotKeyID(signature: 0x5354524B, id: 1) // STRK
        guard RegisterEventHotKey(
            UInt32(kVK_Escape), UInt32(controlKey | optionKey), identifier,
            GetApplicationEventTarget(), 0, &hotKey
        ) == noErr else {
            uninstall()
            return false
        }
        onStop = action
        return true
    }

    func uninstall() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        onStop = nil
    }
}
