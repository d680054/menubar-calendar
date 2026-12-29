//
//  OutputService.swift
//  Clipboard and file output. Runs only after the overlays are gone.
//

import AppKit
import UniformTypeIdentifiers

@MainActor
final class OutputService {
    private var savePanel: NSSavePanel?

    /// The clipboard always gets PNG, whatever the file format setting is.
    @discardableResult
    func copy(_ shot: Screenshot, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let data = ImageExport.data(shot.image, format: .png, scale: shot.scale) else {
            Self.showError(screenshotText("复制失败", "Copy failed"), detail: "PNG")
            return false
        }
        return put(data, on: pasteboard)
    }

    /// Puts an encoded PNG on the clipboard.
    func put(_ data: Data, on pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        if !pasteboard.setData(data, forType: .png) {
            Self.showError(screenshotText("复制失败", "Copy failed"),
                           detail: screenshotText("无法写入剪贴板。", "Could not write to the clipboard."))
            return false
        }
        return true
    }

    /// `completion` gets the written file, or nil if nothing was written.
    func save(_ shot: Screenshot, completion: @escaping (URL?) -> Void) {
        let format = ScreenshotSettings.shared.format
        write(ImageExport.data(shot.image, format: format, scale: shot.scale),
              format: format, completion: completion)
    }

    /// Writes an already encoded image where Save would.
    func write(_ data: Data?, format: ImageFormat,
               completion: @escaping (URL?) -> Void) {
        let settings = ScreenshotSettings.shared
        guard let data else {
            Self.showError(screenshotText("保存失败", "Save failed"), detail: format.rawValue)
            completion(nil)
            return
        }
        let name = FileNameRule.baseName(for: Date())

        if let folder = settings.saveFolder {
            let url = FileNameRule.unusedURL(in: folder, baseName: name, ext: format.rawValue) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            do {
                try data.write(to: url, options: .withoutOverwriting)
                completion(url)
                return
            } catch {
                // Keep the image: report, then let the user pick another place.
                Self.showError(screenshotText("无法保存到所选文件夹", "Could not save to the chosen folder"),
                               detail: error.localizedDescription)
            }
        }
        ask(data: data, fileName: "\(name).\(format.rawValue)", format: format, completion: completion)
    }

    private func ask(data: Data, fileName: String, format: ImageFormat,
                     completion: @escaping (URL?) -> Void) {
        let previous = NSWorkspace.shared.frontmostApplication
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = [format == .png ? .png : .jpeg]
        panel.canCreateDirectories = true
        panel.level = .modalPanel
        savePanel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                self?.savePanel = nil
                var saved: URL?
                if response == .OK, let url = panel.url {
                    do {
                        try data.write(to: url, options: .atomic)
                        saved = url
                    } catch {
                        Self.showError(screenshotText("保存失败", "Save failed"),
                                       detail: error.localizedDescription)
                        self?.ask(data: data, fileName: fileName, format: format, completion: completion)
                        return
                    }
                }
                // Hand focus back so the user can keep working (and paste).
                if previous != NSRunningApplication.current { previous?.activate() }
                completion(saved)
            }
        }
    }

    /// Writes what Save would, into our temporary folder, and opens it in
    /// Preview (or the default image app). `completion` gets any error.
    func openInPreview(_ shot: Screenshot, completion: @escaping (Error?) -> Void) {
        do { open(try writeForPreview(shot, in: PreviewFiles.folder), completion: completion) }
        catch { completion(error) }
    }

    /// The same for an already encoded image.
    func openInPreview(_ data: Data, format: ImageFormat,
                       completion: @escaping (Error?) -> Void) {
        do { open(try writeForPreview(data, format: format, in: PreviewFiles.folder), completion: completion) }
        catch { completion(error) }
    }

    private func open(_ url: URL, completion: @escaping (Error?) -> Void) {
        let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            DispatchQueue.main.async { completion(error) }
        }
        let workspace = NSWorkspace.shared
        if let preview = workspace.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
            workspace.open([url], withApplicationAt: preview,
                           configuration: NSWorkspace.OpenConfiguration(), completionHandler: done)
        } else {
            workspace.open(url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: done)
        }
    }

    func writeForPreview(_ shot: Screenshot, in folder: URL) throws -> URL {
        let settings = ScreenshotSettings.shared
        let format = settings.format
        guard let data = ImageExport.data(shot.image, format: format, scale: shot.scale) else {
            throw CaptureError.cropFailed
        }
        return try writeForPreview(data, format: format, in: folder)
    }

    /// A share menu for what Save would write, kept like the files Preview
    /// gets: not in the save folder and not on the clipboard.
    func shareSheet(_ shot: Screenshot, in folder: URL = PreviewFiles.folder) throws -> ShareSheet {
        ShareSheet(file: try writeForPreview(shot, in: folder))
    }

    func shareSheet(_ data: Data, format: ImageFormat, in folder: URL = PreviewFiles.folder) throws -> ShareSheet {
        ShareSheet(file: try writeForPreview(data, format: format, in: folder))
    }

    private func writeForPreview(_ data: Data, format: ImageFormat, in folder: URL) throws -> URL {
        let name = FileNameRule.baseName(for: Date())
        return try PreviewFiles.write(data, baseName: name, ext: format.rawValue, in: folder)
    }

    /// For a failed action: the capture can still be saved.
    static func offerSave(_ title: String, detail: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: screenshotText("保存…", "Save…"))
        alert.addButton(withTitle: screenshotText("关闭", "Close"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Before an unsaved scrolling capture is thrown away. True to discard.
    static func confirmDiscard() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = screenshotText("丢弃滚动截图？", "Discard the scrolling capture?")
        alert.informativeText = screenshotText("它还没有复制或保存，丢弃后无法找回。",
                                               "It has not been copied or saved and cannot be recovered.")
        alert.addButton(withTitle: screenshotText("保留", "Keep"))
        alert.addButton(withTitle: screenshotText("丢弃", "Discard"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func bringSavePanelForward() {
        guard let savePanel else { return }
        NSApp.activate(ignoringOtherApps: true)
        savePanel.makeKeyAndOrderFront(nil)
    }

    static func showError(_ title: String, detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}
