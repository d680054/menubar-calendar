//
//  ScreenshotSettingsView.swift
//  The "Screenshot" settings tab.
//

import SwiftUI
import AppKit

struct ScreenshotSettingsView: View {
    @ObservedObject private var controller = ScreenshotController.shared
    @AppStorage("calendar.language") private var language = "zh"
    @State private var format = ScreenshotSettings.shared.format
    @State private var folder = ScreenshotSettings.shared.saveFolder
    @State private var permitted = CGPreflightScreenCaptureAccess()
    @State private var margin = ScreenshotSettings.shared.margin
    @State private var windowShadow = ScreenshotSettings.shared.windowShadow
    @State private var transparent = ScreenshotSettings.shared.transparentBackground
    @State private var notifies = ScreenshotSettings.shared.notifies
    @State private var playsSound = ScreenshotSettings.shared.playsSound
    @State private var haptics = ScreenshotSettings.shared.haptics
    @State private var nameRule = ScreenshotSettings.shared.fileNameTemplate
    @State private var notificationsDenied = false
    @AppStorage(CaptureNotifier.errorKey) private var notificationError = ""

    private func text(_ zh: String, _ en: String) -> String { language == "en" ? en : zh }

    var body: some View {
        Form {
            if ScreenshotController.isSupported {
                settings
            } else {
                Text(text("截图功能需要 macOS 14 或更高版本。", "Screenshots need macOS 14 or later."))
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear { refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private func refreshPermissions() {
        permitted = CGPreflightScreenCaptureAccess()
        CaptureNotifier.shared.isDenied { denied in
            DispatchQueue.main.async { notificationsDenied = denied }
        }
    }

    private func toggle(_ zh: String, _ en: String, _ value: Binding<Bool>,
                        _ save: @escaping (Bool) -> Void, hint: (String, String)? = nil) -> some View {
        Toggle(isOn: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; save($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text(zh, en))
                if let hint {
                    Text(text(hint.0, hint.1)).font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    private var tagNames: [String: (String, String)] {
        ["date": ("日期", "Date"), "time": ("时间", "Time"), "scale": ("倍率", "Scale"),
         "year": ("年", "Year"), "month": ("月", "Month"), "day": ("日", "Day"), "hour": ("时", "Hour"),
         "minute": ("分", "Minute"), "second": ("秒", "Second"), "weekday": ("星期", "Weekday")]
    }

    private func setNameRule(_ rule: String) {
        nameRule = rule
        ScreenshotSettings.shared.fileNameTemplate = rule
    }

    @ViewBuilder
    private var settings: some View {
        Section(header: Text(text("快捷键", "Shortcut"))) {
            HStack {
                Text(text("截图", "Take screenshot"))
                Spacer()
                ShortcutRecorder(title: controller.shortcut?.displayString
                                 ?? text("点击录制", "Click to record"))
                    .fixedSize()
                Button(text("清除", "Clear")) { controller.setShortcut(nil) }
                    .disabled(controller.shortcut == nil)
            }
            if let error = controller.registrationError {
                Text(error).font(.caption).foregroundColor(.red)
            }
        }

        Section(header: Text(text("截图", "Screenshot"))) {
            toggle("拖选区域加边距", "Create a margin around drag-selected area", $margin,
                   { ScreenshotSettings.shared.margin = $0 },
                   hint: ("完成截图时按住 Option 可临时切换。", "You can hold Option to toggle when finishing the capture."))
            toggle("单窗口截图加阴影", "Shadow effect for single window selection", $windowShadow,
                   { ScreenshotSettings.shared.windowShadow = $0 },
                   hint: ("选择窗口时按住 Option 可临时切换。按住 Shift 点击可选多个窗口。",
                          "You can hold Option to toggle when selecting window. Shift+click selects several windows."))
            toggle("完成后显示通知", "Show notification when complete", $notifies,
                   { ScreenshotSettings.shared.notifies = $0 })
            if notifies && (notificationsDenied || !notificationError.isEmpty) {
                HStack {
                    Text(notificationsDenied
                         ? text("系统通知已关闭。", "Notifications are turned off.")
                         : text("通知发送失败：", "Notification failed: ") + notificationError)
                        .font(.caption).foregroundColor(.orange)
                    Spacer()
                    Button(text("打开系统设置", "Open System Settings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            toggle("完成后播放声音", "Play sound when complete", $playsSound,
                   { ScreenshotSettings.shared.playsSound = $0 })
            toggle("触控板震动反馈", "Trackpad vibrate feedback", $haptics,
                   { ScreenshotSettings.shared.haptics = $0 })
        }

        Section(header: Text(text("保存", "Saving"))) {
            Picker(text("文件格式", "File format"), selection: Binding(
                get: { format },
                set: { format = $0; ScreenshotSettings.shared.format = $0 }
            )) {
                ForEach(ImageFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            toggle("透明背景", "Transparent background", $transparent,
                   { ScreenshotSettings.shared.transparentBackground = $0 })
                .disabled(format != .png)

            HStack {
                Text(text("保存位置", "Save folder"))
                Spacer()
                Text(folder.map { ($0.path as NSString).abbreviatingWithTildeInPath }
                     ?? text("未指定（保存时询问）", "Unspecified (Save asks)"))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                Spacer()
                Button(text("选择…", "Choose…")) { chooseFolder() }
                Button(text("清除", "Clear")) { setFolder(nil) }
                    .disabled(folder == nil)
            }
        }

        Section(header: Text(text("文件名规则", "File name rules"))) {
            TextField(text("规则", "Rule"), text: Binding(get: { nameRule }, set: { setNameRule($0) }))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))], alignment: .leading, spacing: 6) {
                ForEach(FileNameRule.tags, id: \.self) { tag in
                    Button(tagNames[tag].map { text($0.0, $0.1) } ?? tag) { setNameRule(nameRule + "{\(tag)}") }
                        .help("{\(tag)}")
                }
            }
            HStack {
                Text(text("预览", "Preview"))
                Spacer()
                Text(FileNameRule.baseName(for: Date(), template: nameRule, scale: 2) + ".\(format.rawValue)")
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                Spacer()
                Button(text("恢复默认", "Reset")) { setNameRule(FileNameRule.defaultTemplate) }
                    .disabled(nameRule == FileNameRule.defaultTemplate)
            }
        }

        Section(header: Text(text("权限", "Permission"))) {
            HStack {
                Text(text("屏幕录制", "Screen Recording"))
                Spacer()
                Text(permitted ? text("已允许", "Allowed") : text("未允许", "Not allowed"))
                    .foregroundColor(permitted ? .green : .orange)
            }
            HStack {
                Spacer()
                Button(text("打开系统设置", "Open System Settings")) {
                    PermissionPrompt.openSystemSettings()
                }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK { setFolder(panel.url) }
    }

    private func setFolder(_ url: URL?) {
        folder = url
        ScreenshotSettings.shared.saveFolder = url
    }
}
