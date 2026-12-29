//
//  MenubarCalendarApp.swift
//  App entry point. Uses AppKit AppDelegate + NSStatusItem + NSPopover for full
//  control over the menu bar item and popover lifecycle in an accessory app.
//

import SwiftUI
import AppKit
import ServiceManagement
import os

@main
struct MenubarCalendarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No scenes needed — all UI is managed programmatically by AppDelegate.
    }
}

/// Borderless panel that can become key (for ESC handling) while staying a
/// non-activating, popover-style window we fully control.
final class CalendarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// AppKit container: a native NSVisualEffectView sits at the bottom, the
/// SwiftUI hosting view is layered above it, both pinned to all edges.
/// Draws the subtle cool-blue wash across the top of the panel.
final class TopTintView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let blue = NSColor(srgbRed: 0xEA / 255.0, green: 0xF3 / 255.0, blue: 0xFA / 255.0, alpha: 1.0)
        let colors = [
            blue.withAlphaComponent(0.85).cgColor,
            blue.withAlphaComponent(0.0).cgColor
        ] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0.0, 1.0]
        ) else { return }

        ctx.saveGState()
        ctx.clip(to: bounds)
        // Unflipped coordinates: y = bounds.height is the top edge.
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: bounds.height),
            end: CGPoint(x: 0, y: 0),
            options: []
        )
        ctx.restoreGState()
    }
}

final class GlassContainerView: NSView {
    init(hostingView: NSView) {
        super.init(frame: .zero)

        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.isEmphasized = false
        effect.translatesAutoresizingMaskIntoConstraints = false

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        // Light white tint above the material so the glass stays bright over
        // flat backgrounds while still showing what is behind it.
        let tint = NSView()
        tint.wantsLayer = true
        tint.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.62).cgColor
        tint.translatesAutoresizingMaskIntoConstraints = false

        // Subtle cool-blue wash across the top of the panel, like the reference.
        let topTint = TopTintView()
        topTint.translatesAutoresizingMaskIntoConstraints = false

        addSubview(effect)
        addSubview(tint)
        addSubview(topTint)
        addSubview(hostingView)

        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.62).cgColor

        NSLayoutConstraint.activate([
            effect.leadingAnchor.constraint(equalTo: leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: trailingAnchor),
            effect.topAnchor.constraint(equalTo: topAnchor),
            effect.bottomAnchor.constraint(equalTo: bottomAnchor),
            tint.leadingAnchor.constraint(equalTo: leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: trailingAnchor),
            tint.topAnchor.constraint(equalTo: topAnchor),
            tint.bottomAnchor.constraint(equalTo: bottomAnchor),
            topTint.leadingAnchor.constraint(equalTo: leadingAnchor),
            topTint.trailingAnchor.constraint(equalTo: trailingAnchor),
            topTint.topAnchor.constraint(equalTo: topAnchor),
            topTint.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.45),
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    let manager = CalendarManager()
    private var statusItem: NSStatusItem!
    /// The right-click menu while it is open.
    private var statusMenu: NSMenu?
    private var panel: CalendarPanel?
    private var panelHost: NSHostingView<AnyView>?
    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var titleUpdateTimer: Timer?
    private var settingsWindow: NSWindow?
    private static let settingsSize = NSSize(width: 480, height: 560)
    private static let settingsLog = Logger(subsystem: "com.example.menubar-calendar", category: "settings")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent app — no dock icon.
        NSApp.setActivationPolicy(.accessory)

        // Minimal main menu so ⌘Q works from the keyboard.
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "退出 MenubarCalendar",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu

        // Standard editing commands so ⌘X/C/V/A work in text fields.
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        NSApp.mainMenu = mainMenu

        // Load persisted settings into the manager before scheduling.
        manager.refreshInterval = AppSettings.shared.refreshInterval
        manager.startScheduling()

        // Launch at login (default on) so the menu bar item never disappears.
        if UserDefaults.standard.object(forKey: "launchAtLogin") == nil {
            UserDefaults.standard.set(true, forKey: "launchAtLogin")
        }
        applyLaunchAtLogin()

        // Create status bar item.
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateTitle()

        if let button = statusItem.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Build the calendar panel up front so the first click is instant.
        _ = makePanel()

        // Observe manager changes to update the menu bar title.
        _ = manager.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateTitle() }
        }

        // Also refresh title periodically (for date/term display).
        titleUpdateTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.updateTitle()
        }

        // Observe settings window open request from popover.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOpenSettingsWindow),
            name: .openSettingsWindow,
            object: nil
        )

        // Observe menu bar title update requests from settings view.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleUpdateMenuBarTitle),
            name: .updateMenuBarTitle,
            object: nil
        )

        // Resize the popover panel when the inline note editor opens/closes.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePanelHeightChanged(_:)),
            name: .calendarPanelHeightChanged,
            object: nil
        )

        // Observe launch-at-login toggles from settings.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleUpdateLaunchAtLogin),
            name: .updateLaunchAtLogin,
            object: nil
        )

        // Global screenshot shortcut (macOS 14+).
        ScreenshotController.shared.onCaptured = { [weak self] in
            self?.closePanel()
            // A timed screenshot has it in the picture; the overlay needs the clicks.
            self?.statusMenu?.cancelTracking()
        }
        ScreenshotController.shared.start()

        // Fetch at launch only when the cache is stale (weekly cadence).
        manager.refreshIfStale()

        // Debug aid: show the popover immediately when MBCAL_SHOW_POPOVER=1.
        if ProcessInfo.processInfo.environment["MBCAL_SHOW_POPOVER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.showPanel()
            }
        }

        // Debug aid: open the settings window immediately when MBCAL_OPEN_SETTINGS=1.
        if ProcessInfo.processInfo.environment["MBCAL_OPEN_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                NotificationCenter.default.post(name: .openSettingsWindow, object: nil)
            }
        }

        // Debug aid: show a tooltip anchored near the right screen edge when
        // MBCAL_TOOLTIP_DEMO=1 (verifies text sizing and edge flipping).
        if ProcessInfo.processInfo.environment["MBCAL_TOOLTIP_DEMO"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                TooltipController.shared.show(
                    "VIC Summer Holidays (2026–27)\nVIC Public Holiday",
                    anchor: NSPoint(x: visible.maxX - 24, y: visible.midY)
                )
            }
        }

        // Debug aid: open the note editor for today when MBCAL_NOTE_DEMO=1
        // (combine with MBCAL_SHOW_POPOVER=1).
        if ProcessInfo.processInfo.environment["MBCAL_NOTE_DEMO"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                NotificationCenter.default.post(name: .calendarNoteDemo, object: nil)
            }
        }

    }

    private func updateTitle() {
        let mode = AppSettings.shared.menuBarMode
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"

        let language = AppSettings.shared.language
        switch mode {
        case .dateOnly:
            let today = Date()
            let monthFormatter = DateFormatter()
            monthFormatter.locale = Locale(identifier: "en_US")
            monthFormatter.dateFormat = "MMM"
            let month = monthFormatter.string(from: today).uppercased()
            let day = Calendar.current.component(.day, from: today)
            statusItem.button?.title = ""
            statusItem.button?.image = makeCalendarPageIcon(day: day, month: month)
        case .dateNumber:
            statusItem.button?.title = ""
            statusItem.button?.image = makeDayNumberIcon(
                day: Calendar.current.component(.day, from: Date())
            )
        case .dateDayMonth:
            let f = DateFormatter()
            f.locale = Locale(identifier: language == "en" ? "en_US" : "zh_CN")
            f.dateFormat = language == "en" ? "d MMM" : "M月d日"
            statusItem.button?.image = nil
            statusItem.button?.title = f.string(from: Date())
        case .dateWeekdayDayMonth:
            let f = DateFormatter()
            f.locale = Locale(identifier: language == "en" ? "en_US" : "zh_CN")
            f.dateFormat = language == "en" ? "EEE d MMM" : "EEE M月d日"
            statusItem.button?.image = nil
            statusItem.button?.title = f.string(from: Date())
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        debugLog("toggle event=\(String(describing: NSApp.currentEvent?.type)) panelVisible=\(panel?.isVisible ?? false)")
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
            return
        }
        if panel?.isVisible == true {
            closePanel()
        } else {
            showPanel()
        }
    }

    @discardableResult
    private func makePanel() -> NSHostingView<AnyView> {
        if let panelHost { return panelHost }

        let hostingView = NSHostingView(rootView: AnyView(PopoverContentView().environmentObject(manager)))
        let container = GlassContainerView(hostingView: hostingView)

        let panel = CalendarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = container
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]

        self.panel = panel
        self.panelHost = hostingView
        return hostingView
    }

    private func debugLog(_ msg: String) {
        let line = "\(Date()) \(msg)\n"
        if let data = line.data(using: .utf8) {
            if let handle = FileHandle(forWritingAtPath: "/tmp/mbcal_toggle.log") {
                handle.seekToEndOfFile(); handle.write(data); try? handle.close()
            } else {
                try? data.write(to: URL(fileURLWithPath: "/tmp/mbcal_toggle.log"))
            }
        }
    }

    private func showPanel() {
        debugLog("showPanel called")
        guard let button = statusItem.button, let buttonWindow = button.window else { debugLog("no button/window"); return }
        // Tell the popover view to refresh "today" and jump to the current month.
        NotificationCenter.default.post(name: .calendarPanelWillShow, object: nil)
        let host = makePanel()
        host.layoutSubtreeIfNeeded()

        var size = host.fittingSize
        if size.width < 50 || size.height < 50 {
            size = NSSize(width: 300, height: 420)
        }
        size.width = 300
        debugLog("size=\(size)")
        guard size.width > 0, size.height > 0 else { debugLog("size zero"); return }

        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var x = buttonRect.midX - size.width / 2
        var y = buttonRect.minY - size.height - 6
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
            y = max(y, visible.minY + 8)
        }

        panel?.setContentSize(size)
        panel?.setFrameOrigin(NSPoint(x: x, y: y))
        panel?.orderFrontRegardless()
        panel?.makeKey()
        debugLog("panel ordered front visible=\(panel?.isVisible ?? false) frame=\(String(describing: panel?.frame))")
        installDismissMonitors()
    }

    private func closePanel() {
        removeDismissMonitors()
        TooltipController.shared.hide()
        debugLog("closePanel")
        panel?.orderOut(nil)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePanel()
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.closePanel()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        outsideClickMonitor = nil
        escapeMonitor = nil
    }

    /// Right-click menu on the status item: refresh, settings, quit.
    private func showStatusMenu() {
        let menu = NSMenu()

        let refresh = NSMenuItem(title: "刷新日历", action: #selector(menuRefresh), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        if ScreenshotController.isSupported {
            let screenshot = NSMenuItem(title: screenshotText("截图", "Screenshot"),
                                        action: #selector(menuScreenshot), keyEquivalent: "")
            screenshot.target = self
            menu.addItem(screenshot)

            let timed = NSMenuItem(title: screenshotText("定时截图", "Timed Screenshot"), action: nil, keyEquivalent: "")
            let delays = NSMenu()
            for seconds in TimedCapture.delays {
                let item = NSMenuItem(title: screenshotText("\(seconds) 秒", "\(seconds) Seconds"),
                                      action: #selector(menuTimed(_:)), keyEquivalent: "")
                item.target = self
                item.tag = seconds
                delays.addItem(item)
            }
            timed.submenu = delays
            menu.addItem(timed)

            if MainActor.assumeIsolated({ ScreenshotController.shared.isCountingDown }) {
                let cancel = NSMenuItem(title: screenshotText("取消定时截图", "Cancel Timed Screenshot"),
                                        action: #selector(menuCancelTimed), keyEquivalent: "")
                cancel.target = self
                menu.addItem(cancel)
            }
        }

        // Menus are built on the main thread.
        if MainActor.assumeIsolated({ PinController.shared.hasPins }) {
            let pins = NSMenuItem(title: screenshotText("关闭所有钉图", "Close all pins"),
                                  action: #selector(menuClosePins), keyEquivalent: "")
            pins.target = self
            menu.addItem(pins)
        }

        let settings = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 MenubarCalendar", action: #selector(menuQuit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        if let button = statusItem.button {
            statusMenu = menu
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
            statusMenu = nil
        }
    }

    @objc private func menuRefresh() { manager.refreshAll() }
    @objc private func menuOpenSettings() { handleOpenSettingsWindow(Notification(name: .openSettingsWindow)) }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func menuClosePins() { MainActor.assumeIsolated { PinController.shared.closeAll() } }
    @objc private func menuTimed(_ sender: NSMenuItem) {
        MainActor.assumeIsolated { ScreenshotController.shared.startTimed(seconds: sender.tag) }
    }
    @objc private func menuCancelTimed() { MainActor.assumeIsolated { ScreenshotController.shared.cancelTimed() } }
    @objc private func menuScreenshot() {
        // Let the menu finish fading out so it is not in the picture.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            ScreenshotController.shared.capture()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { ScreenshotController.shared.terminate() }
    }

    func applyLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        let enabled = UserDefaults.standard.bool(forKey: "launchAtLogin")
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("launch-at-login update failed: \(error)")
        }
    }

    @objc private func handleOpenSettingsWindow(_ notification: Notification) {
        closePanel()
        // If window already exists and is visible, just bring it to front.
        if let existingWindow = settingsWindow, existingWindow.isVisible {
            bringForward(existingWindow)
            return
        }

        // Create new settings window with SwiftUI content.
        let hostingController = NSHostingController(rootView: SettingsView().environmentObject(manager))
        // Pin the hosting view to the window's content area instead of letting it
        // resize the window to a collapsed fitting size (the grouped Form's scroll
        // view reports almost no intrinsic height).
        hostingController.sizingOptions = []

        // Standard titled window (no fullSizeContentView): the system titlebar owns
        // its own area, so the traffic-light buttons always receive clicks and the
        // SwiftUI content can never intercept them.
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.settingsSize),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.contentViewController = hostingController
        // The assignment resizes the window to the hosting view, which has no
        // size yet: zero wide, so nothing to see. macOS 27 grows it on ordering
        // front; macOS 15.7.4 does not, and nothing appeared there.
        window.setContentSize(Self.settingsSize)
        window.identifier = NSUserInterfaceItemIdentifier("settings")
        // Never restore a saved frame: with isRestorable left on, macOS keeps the
        // last closed position for this identifier and reopens the window there.
        window.isRestorable = false
        window.title = "设置"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        
        // Handle window close to allow recreation.
        window.delegate = self
        
        settingsWindow = window
        // Lay out the SwiftUI content first so `frame.size` is the real size
        // before we compute the centered origin.
        window.contentView?.layoutSubtreeIfNeeded()
        centerSettingsWindow(window)
        bringForward(window)

        // Re-assert the centered frame on several early runloop ticks: SwiftUI
        // can settle the window's real size a few ticks after ordering front
        // (and macOS may shift a freshly shown LSUIElement window). If the
        // initial origin was computed from a collapsed size, the window would
        // grow down-right from the screen center.
        for delay in [0.0, 0.05, 0.15, 0.35, 0.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                // For finding out what happened on a Mac we cannot try.
                if delay == 0.6 {
                    Self.settingsLog.notice("""
                        settings window: \(NSStringFromRect(window.frame), privacy: .public) \
                        visible \(window.isVisible, privacy: .public) key \(window.isKeyWindow, privacy: .public)
                        """)
                }
                guard let win = self?.settingsWindow, win === window, win.isVisible else { return }
                self?.centerSettingsWindow(win)
            }
        }
    }

    /// Above other apps' windows even if macOS 14 or later declines to make
    /// this menu bar app the active one.
    private func bringForward(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Places the window dead-center on the main screen (true geometric center;
    /// NSWindow.center() sits a little above middle). Uses the window's current
    /// size, and skips degenerate sizes that would otherwise misplace it.
    private func centerSettingsWindow(_ window: NSWindow) {
        let size = window.frame.size
        guard size.width > 50, size.height > 50 else { return }
        guard let screen = NSScreen.main else {
            window.center()
            return
        }
        window.setFrameOrigin(Self.centeredOrigin(size, screen: screen.frame, visible: screen.visibleFrame))
    }

    /// The screen's centre, kept clear of the menu bar and Dock. A window too
    /// tall for the screen keeps its title bar on it.
    static func centeredOrigin(_ size: NSSize, screen: NSRect, visible: NSRect) -> NSPoint {
        NSPoint(x: max(min(screen.midX - size.width / 2, visible.maxX - size.width), visible.minX),
                y: min(max(screen.midY - size.height / 2, visible.minY), visible.maxY - size.height))
    }

    @objc private func handleUpdateMenuBarTitle(_ notification: Notification) {
        updateTitle()
    }

    @objc private func handleUpdateLaunchAtLogin(_ notification: Notification) {
        applyLaunchAtLogin()
    }

    /// Keeps the popover's top edge fixed while its height changes (the note
    /// editor appears below the calendar grid).
    @objc private func handlePanelHeightChanged(_ notification: Notification) {
        guard let height = notification.object as? CGFloat, height > 50,
              let panel, panel.isVisible else { return }
        let current = panel.frame
        guard abs(height - current.height) > 0.5 else { return }
        let newFrame = NSRect(
            x: current.origin.x,
            y: current.maxY - height,
            width: current.width,
            height: height
        )
        panel.setFrame(newFrame, display: true)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Clear reference so next open creates a fresh window.
        if let closingWindow = notification.object as? NSWindow, closingWindow == settingsWindow {
            settingsWindow = nil
        }
    }
}
