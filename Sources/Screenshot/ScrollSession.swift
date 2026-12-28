//
//  ScrollSession.swift
//  One scrolling capture: owns the stream, the windows, the temporary keys and
//  the canvas. Every way out goes through `finish`.
//

import AppKit
import Carbon.HIToolbox

/// The part of one display a scrolling capture follows.
struct ScrollArea {
    var displayID: CGDirectDisplayID
    var screenFrame: CGRect
    var scale: CGFloat
    /// In global AppKit points, on whole pixels.
    var rect: CGRect
    /// The display's own points from its top left, and the size in pixels.
    var source: CGRect
    var width: Int
    var height: Int
    var colorSpace: CGColorSpace
    var region: LastRegion?
}

/// Where a scrolling capture's frames come from.
protocol ScrollSource: AnyObject {
    /// `frame` and `failed` are called off the main thread.
    func start(frame: @escaping (ScrollFrame) -> Void, failed: @escaping (String) -> Void)
    func stop()
}

/// The keys held only while capturing.
protocol ScrollKeys: AnyObject {
    /// False if either key could not be taken.
    func register(done: @escaping () -> Void, cancel: @escaping () -> Void) -> Bool
    func release()
}

/// Bare Return and Esc as system hot keys (no permission needed).
final class ScrollHotKeys: ScrollKeys {
    private let escape = HotKey(number: 2)
    private let enter = HotKey(number: 3)

    func register(done: @escaping () -> Void, cancel: @escaping () -> Void) -> Bool {
        escape.onPress = cancel
        enter.onPress = done
        let first = escape.register(keyCode: UInt32(kVK_Escape), modifiers: 0)
        let second = enter.register(keyCode: UInt32(kVK_Return), modifiers: 0)
        return first == noErr && second == noErr
    }

    func release() {
        escape.unregister()
        enter.unregister()
    }
}

struct ScrollResult {
    var end: ScrollEnd
    /// Nil after Cancel, or if no frame ever arrived.
    var image: CGImage?
    var summary: ScrollSummary
    var error: String?
}

/// State used only on the matching queue.
private final class ScrollWork: @unchecked Sendable {
    var canvas: ScrollCanvas?
    var preview: ScrollPreview?
    var summary = ScrollSummary()
    var full = false
}

@MainActor
final class ScrollSession {
    static var logURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MenubarCalendar/scroll-sessions.json")
    }

    var onFinish: ((ScrollResult) -> Void)?
    /// How long to wait for the first frame.
    var startTimeout: TimeInterval = 5
    /// After Done the stream runs on this long, so the last view is up to date
    /// (a picture still loading at the end).
    var settle: TimeInterval = 0.5
    private var settling = false

    private let area: ScrollArea
    private let source: ScrollSource
    private let keys: ScrollKeys
    private let log: URL?
    private let lifecycle = ScrollLifecycle()
    private let work = ScrollWork()
    private var mailbox: ScrollMailbox<ScrollFrame>!
    private(set) var controls: ScrollControls?
    private var received = false
    private var failure: String?

    init(area: ScrollArea, source: ScrollSource, keys: ScrollKeys, log: URL?) {
        self.area = area
        self.source = source
        self.keys = keys
        self.log = log
        work.summary.started = Date().timeIntervalSince1970
        work.summary.width = area.width
        work.summary.height = area.height
        work.summary.scale = Double(area.scale)
    }

    /// `show` is false in tests.
    func start(show: Bool = true) {
        let visible = NSScreen.screens.first { $0.frame == area.screenFrame }?.visibleFrame ?? area.screenFrame
        let controls = ScrollControls(rect: area.rect, screenFrame: area.screenFrame, visibleFrame: visible)
        controls.onDone = { [weak self] in self?.finish(.done) }
        controls.onCancel = { [weak self] in self?.finish(.cancel) }
        self.controls = controls
        lifecycle.hold { controls.close() }
        if show { controls.present() }
        observeInterruptions()

        let area = self.area, work = self.work
        mailbox = ScrollMailbox { [weak self] frame in
            Self.process(frame, work, area: area) { update in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.apply(update) }
                }
            }
        }
        let mailbox = self.mailbox!
        lifecycle.hold { [source] in source.stop() }
        source.start(frame: { mailbox.submit($0) }, failed: { [weak self] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.failure = message
                    self?.finish(.streamError)
                }
            }
        })

        // Taken last and given back first.
        let taken = keys.register(
            done: { [weak self] in MainActor.assumeIsolated { self?.finish(.done) } },
            cancel: { [weak self] in MainActor.assumeIsolated { self?.finish(.cancel) } })
        lifecycle.hold { [keys] in keys.release() }
        if !taken {
            work.summary.keysFailed = true
            controls.showKeysUnavailable()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + startTimeout) { [weak self] in
            guard let self, !self.received, self.lifecycle.end == nil else { return }
            self.failure = screenshotText("屏幕捕捉超时。", "Screen capture timed out.")
            self.finish(.streamError)
        }
    }

    private struct Update: Sendable {
        var height: Int
        var preview: CGImage?
        var lost: Bool
        var atLimit: Bool
        var partial = false
    }

    /// Runs on the matching queue.
    private nonisolated static func process(_ frame: ScrollFrame, _ work: ScrollWork, area: ScrollArea,
                                            report: (Update) -> Void) {
        guard !work.full else { return }
        let began = CFAbsoluteTimeGetCurrent()
        var update = Update(height: 0, preview: nil, lost: false, atLimit: false)
        var changed: Int?
        if work.canvas == nil {
            work.canvas = ScrollCanvas(first: frame, scale: area.scale)
            work.preview = ScrollPreview(sourceWidth: frame.width,
                                         width: Int(ScrollControls.previewSize.width * 2))
            changed = 0
        } else {
            let step = work.canvas!.add(frame)
            work.summary.note(step, at: Date().timeIntervalSince1970,
                              milliseconds: (CFAbsoluteTimeGetCurrent() - began) * 1000)
            switch step {
            case .still: break
            case .unsure: update.lost = true
            case .added(let from, let atLimit):
                changed = from
                update.atLimit = atLimit
                work.full = atLimit
            }
        }
        let canvas = work.canvas!
        update.height = canvas.height
        update.partial = canvas.partial
        if let changed {
            work.preview!.update(from: canvas, changed: changed)
            let rows = Int(ScrollControls.previewSize.height / ScrollControls.previewSize.width
                           * CGFloat(work.preview!.width))
            update.preview = work.preview!.tail(rows: rows, colorSpace: area.colorSpace)
        }
        report(update)
    }

    private func apply(_ update: Update) {
        guard lifecycle.end == nil else { return }
        received = true
        controls?.show(height: update.height, preview: update.preview)
        if update.lost {
            controls?.show(status: screenshotText("跟不上了，请往回滚一点。仍不行时，请只框选会滚动的部分。",
                                                  "Lost. Scroll back a little, or select only the part that scrolls."),
                           warning: true)
        } else if update.partial {
            controls?.show(status: screenshotText("部分内容不滚动，会在长图里重复。只框选滚动部分更好。",
                                                  "A fixed part will repeat. Better to select only what scrolls."),
                           warning: true)
        } else {
            controls?.show(status: screenshotText("请慢慢向下滚动。回车完成，Esc 取消。",
                                                  "Scroll down slowly. Return: done, Esc: cancel."), warning: false)
        }
        if update.atLimit { finish(.limit) }
    }

    /// Another app or Space becoming active does not end a scrolling capture.
    private func observeInterruptions() {
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name, ScrollEnd)] = [
            (.default, NSApplication.didChangeScreenParametersNotification, .displayChange),
            (workspace, NSWorkspace.willSleepNotification, .sleep),
            (workspace, NSWorkspace.screensDidSleepNotification, .sleep),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, .userSwitch),
            // Locking the screen is not announced by the workspace.
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"), .userSwitch)
        ]
        for (center, name, reason) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if reason == .displayChange { self?.screensChanged() } else { self?.finish(reason) }
                }
            }
            lifecycle.hold { center.removeObserver(token) }
        }
    }

    /// Only a change to the captured display ends the capture.
    func screensChanged(_ screens: [(id: CGDirectDisplayID, frame: CGRect, scale: CGFloat)]? = nil) {
        let now = screens ?? NSScreen.screens.map {
            (($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0,
             $0.frame, $0.backingScaleFactor)
        }
        if !now.contains(where: { $0.id == area.displayID && $0.frame == area.screenFrame && $0.scale == area.scale }) {
            finish(.displayChange)
        }
    }

    func finish(_ reason: ScrollEnd) {
        // Done waits a moment; anything else ends at once, also during the wait.
        if reason == .done && received && settle > 0 && lifecycle.end == nil {
            guard !settling else { return }
            settling = true
            DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
                self?.end(.done)
            }
            return
        }
        end(reason)
    }

    private func end(_ reason: ScrollEnd) {
        // Releases the keys, the stream, the windows and the observers, once.
        guard lifecycle.finish(reason) else { return }
        let work = self.work, area = self.area, log = self.log, failure = self.failure
        let deliver = onFinish
        onFinish = nil
        mailbox.close(discard: !reason.keeps) { replaced in
            let image = reason.keeps ? work.canvas?.image(colorSpace: area.colorSpace) : nil
            work.canvas = nil
            work.preview = nil
            work.summary.replacedWhileBusy = replaced
            work.summary.finalHeight = image?.height ?? 0
            work.summary.close(reason, at: Date().timeIntervalSince1970)
            let summary = work.summary
            if let log { try? ScrollLog.append(summary, to: log) }
            DispatchQueue.main.async {
                deliver?(ScrollResult(end: reason, image: image, summary: summary, error: failure))
            }
        }
        // The process is about to go: let the log be written.
        if reason == .quit { mailbox.wait() }
    }
}
