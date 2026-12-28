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
        .onAppear { permitted = CGPreflightScreenCaptureAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permitted = CGPreflightScreenCaptureAccess()
        }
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

        Section(header: Text(text("保存", "Saving"))) {
            Picker(text("文件格式", "File format"), selection: Binding(
                get: { format },
                set: { format = $0; ScreenshotSettings.shared.format = $0 }
            )) {
                ForEach(ImageFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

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
