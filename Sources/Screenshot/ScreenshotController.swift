//
//  ScreenshotController.swift
//  Entry point for screenshots: owns the hot key, starts at most one capture
//  session, and performs the output once the overlays are gone.
//

import AppKit

/// Screenshot UI text, following the calendar's language setting.
func screenshotText(_ zh: String, _ en: String) -> String {
    AppSettings.shared.language == "en" ? en : zh
}

@MainActor
final class ScreenshotController: ObservableObject {
    static let shared = ScreenshotController()

    nonisolated static var isSupported: Bool {
        if #available(macOS 14.0, *) { return true }
        return false
    }

    @Published private(set) var shortcut: Shortcut?
    @Published private(set) var registrationError: String?

    /// Called once the screen is frozen, so the calendar popover can close.
    var onCaptured: (() -> Void)?

    private let hotKey = HotKey()
    private let output = OutputService()
    private var session: CaptureSession?
    /// True from the shortcut press until the output step is over.
    private var busy = false
    /// True only while waiting for the screen images.
    private var capturing = false
    private var captureGeneration = 0
    private var didRequestPermission = false

    private init() {
        shortcut = ScreenshotSettings.shared.shortcut
    }

    // MARK: Shortcut

    func start() {
        guard Self.isSupported else { return }
        hotKey.onPress = { [weak self] in
            MainActor.assumeIsolated { self?.capture() }
        }
        registerShortcut()
    }

    func setShortcut(_ new: Shortcut?) {
        ScreenshotSettings.shared.shortcut = new
        shortcut = new
        registerShortcut()
    }

    /// Released while the recorder listens, so the current keys can be typed.
    func suspendShortcut() { hotKey.unregister() }

    func registerShortcut() {
        registrationError = nil
        guard Self.isSupported else { return }
        guard let shortcut else {
            hotKey.unregister()
            return
        }
        let status = hotKey.register(shortcut)
        if status != noErr {
            registrationError = screenshotText(
                "无法注册快捷键 \(shortcut.displayString)（错误 \(status)），请换一个。",
                "Could not register \(shortcut.displayString) (error \(status)). Choose another.")
        }
    }

    // MARK: Capture

    func capture() {
        guard #available(macOS 14.0, *) else { return }
        if busy {
            output.bringSavePanelForward()
            return
        }
        busy = true

        guard CGPreflightScreenCaptureAccess() else {
            // The system prompt is requested once per launch; after that only
            // our explanation is shown.
            if !didRequestPermission {
                didRequestPermission = true
                _ = CGRequestScreenCaptureAccess()
            }
            PermissionPrompt.show()
            busy = false
            return
        }

        capturing = true
        captureGeneration += 1
        let generation = captureGeneration
        let screens = NSScreen.screens
        let windows = CaptureService.onScreenWindows()

        Task { @MainActor in
            do {
                let displays = try await CaptureService.captureDisplays(screens)
                guard generation == self.captureGeneration else { return }
                self.capturing = false
                guard screens.map(\.frame) == NSScreen.screens.map(\.frame) else {
                    throw CaptureError.displaysChanged
                }
                self.present(displays, windows: windows)
            } catch {
                guard generation == self.captureGeneration else { return }
                self.capturing = false
                self.fail(error)
            }
        }

        // A capture that never returns must not leave the shortcut dead.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.capturing,
                  generation == self.captureGeneration else { return }
            self.capturing = false
            self.captureGeneration += 1
            self.fail(CaptureError.timedOut)
        }
    }

    private func present(_ displays: [DisplayCapture], windows: [WindowInfo]) {
        // The display at (0, 0) defines the CoreGraphics coordinate flip.
        guard let primary = displays.first(where: { $0.frame.origin == .zero }) else {
            fail(CaptureError.noDisplay)
            return
        }
        let session = CaptureSession(displays: displays, windows: windows,
                                     primaryHeight: primary.frame.height,
                                     lastRegion: ScreenshotSettings.shared.lastRegion,
                                     drawing: DrawingState(color: ScreenshotSettings.shared.markColor,
                                                           sizes: ScreenshotSettings.shared.markSizes))
        session.onFinish = { [weak self] outcome in self?.finished(outcome) }
        self.session = session
        session.present()
        onCaptured?()
    }

    private func finished(_ outcome: CaptureSession.Outcome) {
        session = nil
        switch outcome {
        case .cancelled:
            busy = false
        case .copy(let shot):
            if output.copy(shot) { remember(shot) }
            busy = false
        case .save(let shot):
            output.save(shot) { [weak self] saved in
                if saved { self?.remember(shot) }
                self?.busy = false
            }
        case .failed(let error):
            fail(error)
        }
    }

    /// R restores this; only kept after a successful copy or save.
    private func remember(_ shot: Screenshot) {
        if let region = shot.region { ScreenshotSettings.shared.lastRegion = region }
    }

    private func fail(_ error: Error) {
        OutputService.showError(
            screenshotText("截图失败", "Screenshot failed"),
            detail: error.localizedDescription + "\n\n" + screenshotText(
                "如果权限开关已打开仍然失败，请在系统设置中移除本应用后重新添加。",
                "If the permission is already on, remove the app from the list in System Settings and add it again."))
        busy = false
    }
}
