import AppKit
import Carbon.HIToolbox

/// Registers one specific global shortcut with macOS. No keyboard event monitor.
@MainActor
final class QuickHideHotKey {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private static let signature: OSType = 0x445A5148 // DZQH
    private var registrationGeneration: UInt32 = 0
    var onPressed: (() -> Void)?
    var enabled: Bool { registration != nil }

    func start(shortcut: QuickHideShortcut = .controlOptionH) -> Bool {
        guard registration == nil else { return true }
        registrationGeneration &+= 1
        if registrationGeneration == 0 { registrationGeneration = 1 }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyReleased))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &key)
            guard result == noErr, key.signature == 0x445A5148 else {
                return OSStatus(eventNotHandledErr)
            }
            let identifier = key.id
            return MainActor.assumeIsolated {
                let owner = Unmanaged<QuickHideHotKey>.fromOpaque(context).takeUnretainedValue()
                guard owner.enabled, owner.registrationGeneration == identifier else {
                    return OSStatus(eventNotHandledErr)
                }
                owner.onPressed?()
                return OSStatus(noErr)
            }
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr, handler != nil else { stop(); return false }
        let key = EventHotKeyID(signature: Self.signature, id: registrationGeneration)
        let keyCode: UInt32
        let modifiers: UInt32
        switch shortcut {
        case .controlOptionH: keyCode = UInt32(kVK_ANSI_H); modifiers = UInt32(controlKey | optionKey)
        case .controlShiftH: keyCode = UInt32(kVK_ANSI_H); modifiers = UInt32(controlKey | shiftKey)
        case .controlOptionD: keyCode = UInt32(kVK_ANSI_D); modifiers = UInt32(controlKey | optionKey)
        }
        let registered = RegisterEventHotKey(keyCode, modifiers,
            key, GetApplicationEventTarget(), 0, &registration)
        guard registered == noErr, registration != nil else {
            stop()
            return false
        }
        return true
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
