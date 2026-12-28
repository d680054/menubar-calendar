//
//  ShortcutRecorder.swift
//  Click, then press the new shortcut. Esc leaves the old one.
//

import SwiftUI
import AppKit

struct ShortcutRecorder: NSViewRepresentable {
    var title: String
    var record: @MainActor (Shortcut) -> Void

    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.idleTitle = title
        button.onRecord = record
    }

    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) {
        button.stopRecording()
    }
}

final class RecorderButton: NSButton {
    var idleTitle = "" { didSet { if monitor == nil { title = idleTitle } } }
    var onRecord: (@MainActor (Shortcut) -> Void)?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(startRecording)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func startRecording() {
        guard monitor == nil else { return }
        title = screenshotText("请按快捷键…", "Type shortcut…")
        MainActor.assumeIsolated { ScreenshotController.shared.suspendShortcut() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.record(event)
            return nil
        }
        // Closing or leaving the window ends recording and restores the hot key.
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.stopRecording()
                })
        }
    }

    private func record(_ event: NSEvent) {
        if event.keyCode == 53 {
            stopRecording()
            return
        }
        let flags = event.modifierFlags
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= Shortcut.command }
        if flags.contains(.shift) { modifiers |= Shortcut.shift }
        if flags.contains(.option) { modifiers |= Shortcut.option }
        if flags.contains(.control) { modifiers |= Shortcut.control }
        let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers,
                                key: Self.keyName(event))
        guard shortcut.isAllowed, !shortcut.key.isEmpty else {
            NSSound.beep()
            return
        }
        removeListeners()
        title = shortcut.displayString
        MainActor.assumeIsolated { onRecord?(shortcut) }
    }

    func stopRecording() {
        guard monitor != nil else { return }
        removeListeners()
        title = idleTitle
        MainActor.assumeIsolated { ScreenshotController.shared.registerShortcut() }
    }

    private func removeListeners() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private static func keyName(_ event: NSEvent) -> String {
        let named: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
            115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
            106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
        ]
        if let name = named[event.keyCode] { return name }
        return (event.charactersIgnoringModifiers ?? "").uppercased()
    }
}
