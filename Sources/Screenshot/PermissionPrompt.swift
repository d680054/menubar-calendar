//
//  PermissionPrompt.swift
//  Explains the Screen Recording permission.
//

import AppKit

@MainActor
enum PermissionPrompt {
    static func openSystemSettings() {
        let link = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = screenshotText("截图需要“屏幕录制”权限",
                                           "Screenshots need the Screen Recording permission")
        alert.informativeText = screenshotText(
            "请在“系统设置 → 隐私与安全性 → 录屏与系统录音”中打开 MenubarCalendar，然后退出并重新打开本应用。",
            "In System Settings → Privacy & Security → Screen & System Audio Recording, turn on MenubarCalendar, then quit and reopen the app.")
        alert.addButton(withTitle: screenshotText("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: screenshotText("关闭", "Close"))
        if alert.runModal() == .alertFirstButtonReturn { openSystemSettings() }
    }
}
