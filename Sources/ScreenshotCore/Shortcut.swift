//
//  Shortcut.swift
//  A global shortcut: virtual key code plus Carbon modifier mask.
//

import Foundation

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    /// Key name captured when the shortcut was recorded ("A", "F5", "Space").
    var key: String

    // Carbon modifier bits (Events.h).
    static let command: UInt32 = 0x0100
    static let shift: UInt32 = 0x0200
    static let option: UInt32 = 0x0800
    static let control: UInt32 = 0x1000

    static let standard = Shortcut(keyCode: 0, modifiers: control | command, key: "A")

    static let functionKeyCodes: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]

    /// The same keys, whatever name was recorded for them.
    func sameKeys(as other: Shortcut?) -> Bool {
        other.map { $0.keyCode == keyCode && $0.modifiers == modifiers } ?? false
    }

    /// Needs ⌘ or ⌃ (macOS 15 restricted Option/Shift-only hot keys), except
    /// for function keys.
    var isAllowed: Bool {
        modifiers & (Self.command | Self.control) != 0 || Self.functionKeyCodes.contains(keyCode)
    }

    var displayString: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + key
    }
}
