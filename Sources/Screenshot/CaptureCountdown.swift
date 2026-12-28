//
//  CaptureCountdown.swift
//  The small countdown before a timed screenshot. It ignores the mouse, never
//  takes focus and keeps counting while menus are open.
//

import AppKit

private final class CountdownPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CaptureCountdown: NSObject {
    static let size = CGSize(width: 260, height: 96)

    private(set) var remaining: Int
    private(set) var running = false
    let panel: NSPanel
    private let number = NSTextField(labelWithString: "")
    private let interval: TimeInterval
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let fire: () -> Void
    private let cancelled: () -> Void

    /// `hint` says how to cancel. `fire` runs at zero with the window already
    /// gone; `cancelled` runs if it ends any other way.
    init(seconds: Int, hint: String, visibleFrame: CGRect, interval: TimeInterval = 1,
         fire: @escaping () -> Void, cancelled: @escaping () -> Void) {
        remaining = seconds
        self.interval = interval
        self.fire = fire
        self.cancelled = cancelled
        let origin = CGPoint(x: visibleFrame.midX - Self.size.width / 2,
                             y: visibleFrame.maxY - Self.size.height - 12)
        panel = CountdownPanel(contentRect: CGRect(origin: origin, size: Self.size),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none

        let content = NSView(frame: CGRect(origin: .zero, size: Self.size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        content.layer?.cornerRadius = 14
        number.frame = CGRect(x: 0, y: 40, width: Self.size.width, height: 50)
        number.font = .monospacedDigitSystemFont(ofSize: 40, weight: .semibold)
        number.alignment = .center
        number.textColor = .white
        let note = NSTextField(wrappingLabelWithString: hint)
        note.frame = CGRect(x: 10, y: 8, width: Self.size.width - 20, height: 30)
        note.font = .systemFont(ofSize: 11)
        note.alignment = .center
        note.textColor = NSColor(white: 0.85, alpha: 1)
        content.addSubview(number)
        content.addSubview(note)
        panel.contentView = content
        number.stringValue = "\(remaining)"
    }

    /// `show` is false in tests.
    func start(show: Bool = true) {
        running = true
        if show { panel.orderFrontRegardless() }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Also while a menu is being tracked.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification),
            // Locking the screen is not announced by the workspace.
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"))
        ]
        for (center, name) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancel() }
            }
            observers.append((center, token))
        }
    }

    func cancel() {
        guard running else { return }
        stop()
        cancelled()
    }

    private func tick() {
        guard running else { return }
        remaining -= 1
        number.stringValue = "\(remaining)"
        guard remaining <= 0 else { return }
        stop()
        fire()
    }

    private func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        panel.orderOut(nil)
    }
}
