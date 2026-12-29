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
    @Published private(set) var timedShortcut: Shortcut?
    @Published private(set) var timedError: String?

    /// Called once the screen is frozen, so the calendar popover can close.
    var onCaptured: (() -> Void)?

    private let hotKey = HotKey()
    private let timedHotKey = HotKey(number: 4)
    /// Running before a timed screenshot; `busy` stays false for it.
    private var countdown: CaptureCountdown?
    private let output = OutputService()
    private var session: CaptureSession?
    /// A running scrolling capture; `busy` stays true for it.
    private var scroll: AnyObject?
    /// The panel with a finished scrolling capture. It does not block new
    /// screenshots.
    private var result: ScrollResultPanel?
    /// True from the shortcut press until the output step is over.
    private var busy = false
    /// True only while waiting for the screen images.
    private var capturing = false
    private var captureGeneration = 0
    private var didRequestPermission = false

    private init() {
        shortcut = ScreenshotSettings.shared.shortcut
        timedShortcut = ScreenshotSettings.shared.timedShortcut
    }

    // MARK: Shortcut

    func start() {
        guard Self.isSupported else { return }
        CaptureNotifier.shared.start()
        PreviewFiles.clean(PreviewFiles.folder)
        PinController.shared.onCopy = { [weak self] shot in
            guard let self, let flat = self.forFile(shot, format: .png) else { return }
            self.output.copy(flat)
        }
        PinController.shared.onSave = { [weak self] shot in self?.saveAgain(shot) }
        hotKey.onPress = { [weak self] in
            MainActor.assumeIsolated { self?.capture() }
        }
        timedHotKey.onPress = { [weak self] in
            MainActor.assumeIsolated { self?.startTimed(seconds: ScreenshotSettings.shared.timedDelay) }
        }
        registerShortcut()
    }

    func setShortcut(_ new: Shortcut?) {
        if let new, new.sameKeys(as: timedShortcut) {
            registerShortcut()
            registrationError = screenshotText("\(new.displayString) 已用于定时截图，请换一个。",
                                               "\(new.displayString) is the timed screenshot's. Choose another.")
            return
        }
        ScreenshotSettings.shared.shortcut = new
        shortcut = new
        registerShortcut()
    }

    func setTimedShortcut(_ new: Shortcut?) {
        if let new, new.sameKeys(as: shortcut) {
            registerShortcut()
            timedError = screenshotText("\(new.displayString) 已用于截图，请换一个。",
                                        "\(new.displayString) takes a screenshot. Choose another.")
            return
        }
        ScreenshotSettings.shared.timedShortcut = new
        timedShortcut = new
        registerShortcut()
    }

    /// Released while the recorder listens, so the current keys can be typed.
    func suspendShortcut() {
        hotKey.unregister()
        timedHotKey.unregister()
    }

    func registerShortcut() {
        timedError = nil
        if Self.isSupported, let timedShortcut {
            let status = timedHotKey.register(timedShortcut)
            if status != noErr {
                timedError = screenshotText(
                    "无法注册快捷键 \(timedShortcut.displayString)（错误 \(status)），请换一个。",
                    "Could not register \(timedShortcut.displayString) (error \(status)). Choose another.")
            }
        } else {
            timedHotKey.unregister()
        }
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
        // The screenshot shortcut stops a countdown.
        if countdown != nil {
            cancelTimed()
            return
        }
        // A question is on screen, or a save panel: finish that first.
        if result?.flow.work == .saving || busy {
            output.bringSavePanelForward()
            return
        }
        if result?.asking == true { return }
        busy = true

        guard CGPreflightScreenCaptureAccess() else {
            askPermission()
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

    private func askPermission() {
        // The system prompt is requested once per launch; after that only
        // our explanation is shown.
        if !didRequestPermission {
            didRequestPermission = true
            _ = CGRequestScreenCaptureAccess()
        }
        PermissionPrompt.show()
    }

    // MARK: Timed capture

    var isCountingDown: Bool { countdown != nil }

    /// Counts down, then captures as usual. Asked again while counting, it
    /// cancels instead.
    func startTimed(seconds: Int) {
        guard Self.isSupported else { return }
        let occupied = busy || result?.flow.work == .saving || result?.asking == true
        switch TimedCapture.action(counting: countdown != nil, busy: occupied,
                                   permitted: CGPreflightScreenCaptureAccess()) {
        case .cancel:
            cancelTimed()
        case .ignore:
            output.bringSavePanelForward()
        case .askPermission:
            askPermission()
        case .start:
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            guard let screen else { return }
            let countdown = CaptureCountdown(
                seconds: seconds, hint: cancelHint, visibleFrame: screen.visibleFrame,
                fire: { [weak self] in
                    self?.countdown = nil
                    // Long enough for the countdown to be off the screen.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        MainActor.assumeIsolated { self?.capture() }
                    }
                },
                cancelled: { [weak self] in self?.countdown = nil })
            self.countdown = countdown
            countdown.start()
        }
    }

    func cancelTimed() { countdown?.cancel() }

    private var cancelHint: String {
        let keys = [shortcut, timedShortcut].compactMap { $0?.displayString }
        if keys.isEmpty {
            return screenshotText("取消：菜单栏右键菜单 →「取消定时截图」",
                                  "To cancel: menu bar menu → Cancel Timed Screenshot")
        }
        let list = keys.joined(separator: screenshotText(" 或 ", " or "))
        return screenshotText("取消：按 \(list)，或从菜单取消",
                              "To cancel: \(list), or Cancel Timed Screenshot in the menu")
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
                                                           coverColor: ScreenshotSettings.shared.coverColor,
                                                           markerColor: ScreenshotSettings.shared.markerColor,
                                                           sizes: ScreenshotSettings.shared.markSizes))
        session.options = ScreenshotSettings.shared.finishOptions
        session.onHaptic = { if ScreenshotSettings.shared.haptics { Feedback.tap() } }
        if #available(macOS 14.0, *) {
            session.captureWindows = { windows, scale, done in
                Task { @MainActor in done(await CaptureService.captureWindows(windows, scale: scale)) }
            }
        }
        session.onFinish = { [weak self] outcome in self?.finished(outcome) }
        session.makeShare = { [weak self] shot in
            guard let self else { throw CocoaError(.userCancelled) }
            let sheet = try self.output.shareSheet(shot)
            sheet.onResult = { [weak self] result in self?.shareEnded(shot, result) }
            return sheet
        }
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
            if output.copy(shot) {
                remember(shot)
                completed(file: nil)
            }
            busy = false
        case .save(let shot):
            output.save(shot) { [weak self] saved in
                if let saved {
                    self?.remember(shot)
                    self?.completed(file: saved)
                }
                self?.busy = false
            }
        case .pin(let shot):
            PinController.shared.pin(shot)
            remember(shot)
            signalDone()
            busy = false
        case .recognize(let shot), .translate(let shot):
            guard let source = shot.textSource else {
                busy = false
                return
            }
            var translate = false
            if case .translate = outcome { translate = true }
            TextWindow.shared.recognize(source, translate: translate) { [weak self] in self?.saveAgain(shot) }
            remember(shot)
            signalDone()
            busy = false
        case .preview(let shot):
            output.openInPreview(shot) { [weak self] error in
                guard let self else { return }
                if let error {
                    if OutputService.offerSave(screenshotText("无法在预览中打开", "Could not open in Preview"),
                                               detail: error.localizedDescription) {
                        self.saveAgain(shot)
                    }
                } else {
                    self.remember(shot)
                    self.signalDone()
                }
                self.busy = false
            }
        case .share(let shot):
            remember(shot)
            busy = false
        case .shareFailed(let shot, let error):
            offerSave(shot, after: error.localizedDescription)
            busy = false
        case .scroll(let area):
            if #available(macOS 14.0, *), result?.flow.replace() ?? true {
                startScroll(area)
            } else {
                busy = false
                result?.takeFocus()
            }
        case .failed(let error):
            fail(error)
        }
    }

    /// The overlay is long gone by now.
    private func shareEnded(_ shot: Screenshot, _ result: ShareResult) {
        switch result {
        case .shared: signalDone()
        case .failed(let detail): offerSave(shot, after: detail)
        case .cancelled: break
        }
    }

    private func offerSave(_ shot: Screenshot, after detail: String) {
        if OutputService.offerSave(screenshotText("分享失败", "Could not share"), detail: detail) {
            saveAgain(shot)
        }
    }

    // MARK: Scrolling capture

    @available(macOS 14.0, *)
    private func startScroll(_ area: ScrollArea) {
        let session = ScrollSession(area: area, source: ScrollStream(area: area), keys: ScrollHotKeys(),
                                    log: ScrollSession.logURL)
        session.onFinish = { [weak self] result in self?.scrollEnded(area, result) }
        scroll = session
        session.start()
    }

    private func scrollEnded(_ area: ScrollArea, _ result: ScrollResult) {
        scroll = nil
        // A failed or cancelled capture leaves no panel behind.
        guard result.end.keeps else {
            busy = false
            return
        }
        guard let image = result.image else {
            OutputService.showError(screenshotText("滚动截图失败", "Scrolling capture failed"),
                                    detail: result.error ?? screenshotText("没有收到画面。", "No picture was received."))
            busy = false
            return
        }
        showResult(Screenshot(image: image, scale: area.scale, rect: area.rect, region: area.region),
                   screen: area.screenFrame, end: result.end, error: result.error)
        busy = false
    }

    private func showResult(_ shot: Screenshot, screen: CGRect, end: ScrollEnd, error: String?) {
        // Say why it stopped by itself.
        let why: String?
        switch end {
        case .limit: why = screenshotText("已达到长度上限，这是已截取的部分。", "The length limit was reached.")
        case .streamError: why = screenshotText("屏幕捕捉中断。", "Screen capture stopped.") + (error.map { " " + $0 } ?? "")
        case .displayChange: why = screenshotText("显示器配置发生了变化。", "The display setup changed.")
        default: why = nil
        }
        let panel = ScrollResultPanel(shot: shot, screenFrame: screen, note: why, output: output)
        panel.onDelivered = { [weak self] file in self?.completed(file: file) }
        panel.onSignal = { [weak self] in self?.signalDone() }
        panel.onRemember = { [weak self] in self?.remember(shot) }
        panel.onClose = { [weak self, weak panel] in
            if self?.result === panel { self?.result = nil }
        }
        result = panel
        panel.show()
    }

    /// The app is quitting: give back the keys and the stream.
    func terminate() {
        cancelTimed()
        if #available(macOS 14.0, *) { (scroll as? ScrollSession)?.finish(.quit) }
    }

    /// Saving something already on screen: a pin, or after a failed action.
    private func saveAgain(_ shot: Screenshot) {
        guard let flat = forFile(shot, format: ScreenshotSettings.shared.format) else { return }
        output.save(flat) { [weak self] saved in
            if let saved { self?.completed(file: saved) }
        }
    }

    /// Transparency only where the settings allow it: a pin keeps it on screen.
    private func forFile(_ shot: Screenshot, format: ImageFormat) -> Screenshot? {
        guard !ScreenshotSettings.shared.finishOptions.transparent || format == .jpg else { return shot }
        var result = shot
        guard let flat = Finishing.compose(shot.image, shape: shot.image, scale: shot.scale,
                                           shadow: nil, transparent: false) else { return nil }
        result.image = flat
        return result
    }

    /// Sound and tap for anything delivered.
    private func signalDone() {
        let settings = ScreenshotSettings.shared
        if settings.playsSound { Feedback.playSound() }
        if settings.haptics { Feedback.tap() }
    }

    /// Only after the clipboard or the file has the image.
    private func completed(file: URL?) {
        let settings = ScreenshotSettings.shared
        signalDone()
        guard settings.notifies else { return }
        CaptureNotifier.shared.post(
            title: file == nil ? screenshotText("已复制", "Copied") : screenshotText("已保存", "Saved"),
            body: file?.lastPathComponent ?? screenshotText("截图已复制到剪贴板。", "Screenshot copied to the clipboard."),
            file: file)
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
