//
//  HotKey.swift
//  One system-wide hot key via Carbon (needs no permission).
//

import Carbon.HIToolbox

final class HotKey {
    var onPress: (() -> Void)?

    private static let signature = OSType(0x4D42_4353) // "MBCS"

    /// Tells this key's presses from those of the app's other keys.
    private let number: UInt32
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    init(number: UInt32 = 1) { self.number = number }

    /// Replaces the current registration. Returns noErr or the Carbon error.
    func register(_ shortcut: Shortcut) -> OSStatus {
        register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers)
    }

    func register(keyCode: UInt32, modifiers: UInt32) -> OSStatus {
        unregister()
        let installed = installHandlerIfNeeded()
        guard installed == noErr else { return installed }
        let id = EventHotKeyID(signature: Self.signature, id: number)
        return RegisterEventHotKey(keyCode, modifiers, id,
                                   GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() -> OSStatus {
        guard handlerRef == nil else { return noErr }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                         EventParamType(typeEventHotKeyID), nil,
                                         MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Every key installs a handler; pass on the ones that are not ours.
            guard read == noErr, id.signature == HotKey.signature, id.id == hotKey.number else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async { hotKey.onPress?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
    }

    deinit {
        unregister()
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
