//
//  Events that reach a capture screen after its session is gone (the share menu
//  keeps the view alive, and macOS may still have events for it). No window is
//  put on screen, the menu and the service are fakes, files go to a temporary
//  folder.
//

import AppKit

func screenshotText(_ zh: String, _ en: String) -> String { en }
setvbuf(stdout, nil, _IONBF, 0)

var checks = 0, failures = 0
func expect<T: Equatable>(_ got: T, _ want: T, _ what: String, line: Int = #line) {
    checks += 1
    if got != want {
        failures += 1
        print("FAIL line \(line): \(what): got \(got), expected \(want)")
    }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("after-capture-\(getpid())")
let screen = CGRect(x: 0, y: 0, width: 600, height: 400)

/// How many frozen screens have been freed.
nonisolated(unsafe) var freed = 0

/// A "screen" whose memory reports when the last image using it has gone.
func picture() -> CGImage {
    let size = 1200 * 800 * 4
    let data = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
    data.initializeMemory(as: UInt8.self, repeating: 153, count: size)
    let provider = CGDataProvider(dataInfo: nil, data: data, size: size) { _, data, _ in
        freed += 1
        UnsafeMutableRawPointer(mutating: data).deallocate()
    }!
    return CGImage(width: 1200, height: 800, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1200 * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

/// Like the system's menu, holds on to the view it was opened from.
@MainActor
final class FakePicker: SharePicker {
    static var last: FakePicker?
    // Weak, as the real picker's is.
    weak var delegate: NSSharingServicePickerDelegate?
    var anchor: NSView?
    func show(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge) { anchor = view }
    func close() {}
}

nonisolated(unsafe) var shared: [URL] = []

enum Route: CaseIterable { case share, copy, save, cancel }

@MainActor
func wait(_ seconds: TimeInterval = 0.02) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

/// What AppKit can still be holding after a capture.
@MainActor
final class Left {
    let view: SelectionView
    let window: OverlayWindow
    let anchor: NSView?
    weak var session: CaptureSession?
    var finished = false
    var sheet: ShareSheet?
    init(view: SelectionView, window: OverlayWindow, anchor: NSView?, session: CaptureSession) {
        self.view = view
        self.window = window
        self.anchor = anchor
        self.session = session
    }
}

/// Runs a capture to its end and drops every reference we hold to the session.
@MainActor
func capture(_ route: Route, image: CGImage, before: ((CaptureSession) -> Void)? = nil) -> Left {
    autoreleasepool {
        let session = CaptureSession(displays: [DisplayCapture(frame: screen, topInset: 0, image: image)],
                                     windows: [], primaryHeight: screen.height)
        var finished = false
        session.onFinish = { _ in finished = true }
        session.pointerLocation = { CGPoint(x: 100, y: 100) }
        let view = session.views[0]
        let window = OverlayWindow(frame: screen, view: view)
        session.mouseDown(at: CGPoint(x: 100, y: 300), display: 0)
        session.mouseDragged(to: CGPoint(x: 400, y: 120))
        session.mouseUp(at: CGPoint(x: 400, y: 120))
        view.updateTrackingAreas()
        window.makeFirstResponder(view)
        before?(session)
        var anchor: NSView?
        var sheet: ShareSheet?
        switch route {
        case .share:
            session.makeShare = { try OutputService().shareSheet($0, in: folder) }
            session.share()
            anchor = FakePicker.last?.anchor
            sheet = session.sharing
            sheet?.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: service)
            wait()
        case .copy: session.copy()
        case .save: session.save()
        case .cancel: session.cancel()
        }
        let left = Left(view: view, window: window, anchor: anchor, session: session)
        left.finished = finished
        left.sheet = sheet
        FakePicker.last?.anchor = nil
        FakePicker.last = nil
        return left
    }
}

let service = NSSharingService(title: "Fake", image: NSImage(), alternateImage: nil) {}

func mouse(_ type: NSEvent.EventType, _ window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: CGPoint(x: 200, y: 200), modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}
func crossing(_ type: NSEvent.EventType, _ window: NSWindow) -> NSEvent {
    NSEvent.enterExitEvent(with: type, location: CGPoint(x: 200, y: 200), modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
}
func key(_ characters: String, _ code: UInt16, _ window: NSWindow, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters,
                     isARepeat: false, keyCode: code)!
}

/// Everything that can still arrive, straight to the view and through its window.
@MainActor
func bombard(_ left: Left) {
    let view = left.view, window = left.window
    view.mouseMoved(with: mouse(.mouseMoved, window))
    view.mouseEntered(with: crossing(.mouseEntered, window))
    view.mouseExited(with: crossing(.mouseExited, window))
    view.mouseDown(with: mouse(.leftMouseDown, window))
    view.mouseDragged(with: mouse(.leftMouseDragged, window))
    view.mouseUp(with: mouse(.leftMouseUp, window))
    view.rightMouseDown(with: mouse(.rightMouseDown, window))
    view.flagsChanged(with: key("", 56, window, .shift))
    for (c, code): (String, UInt16) in [("\u{1B}", 53), ("\r", 36), ("f", 3), ("r", 15), ("c", 8), ("1", 18),
                                        ("t", 17), ("o", 31), ("l", 37), ("p", 35), ("s", 1), ("", 51), ("", 123)] {
        view.keyDown(with: key(c, code, window))
    }
    for c in ["s", "z", "c", "v"] { _ = view.performKeyEquivalent(with: key(c, 0, window, .command)) }
    view.cursorUpdate(with: crossing(.cursorUpdate, window))
    view.scrollWheel(with: mouse(.mouseMoved, window))
    view.updateTrackingAreas()
    view.needsLayout = true
    view.layoutSubtreeIfNeeded()
    view.hover(at: CGPoint(x: 200, y: 200))
    view.dismissHint()
    view.refresh()
    for type: NSEvent.EventType in [.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown] {
        window.sendEvent(mouse(type, window))
    }
    window.sendEvent(key("\u{1B}", 53, window))
    // The toolbar button the menu was opened from, and its neighbours.
    for case let button as NSButton in (left.anchor?.superview?.subviews ?? []) {
        _ = button.target?.perform(button.action, with: button)
    }
    // A hint's timer.
    wait(0.01)
}

/// Puts a hint timer, a tool and half-typed text in flight before the end.
@MainActor
func busyScreen(_ session: CaptureSession) {
    let view = session.views[0]
    session.choose(.text)
    session.mouseDown(at: CGPoint(x: 200, y: 200), display: 0)
    session.mouseUp(at: CGPoint(x: 200, y: 200))
    if let button = view.buttonFrame(.copy)?.button {
        view.hover(at: CGPoint(x: button.midX, y: button.midY))
    }
}

@MainActor
func checkQuiet(_ left: Left, _ name: String) {
    left.view.updateTrackingAreas()
    expect(left.view.trackingAreas.count, 0, "\(name): no tracking areas, even after an update")
    expect(left.window.ignoresMouseEvents, true, "\(name): the window ignores the mouse")
    expect(left.window.firstResponder === left.view, false, "\(name): not first responder")
    expect(left.view.acceptsFirstResponder, false, "\(name): and will not be again")
}

@MainActor
func run() {
    ShareSheet.makePicker = { file in
        if file.path.hasPrefix(PreviewFiles.folder.path) { shared.append(file) }
        let picker = FakePicker(); FakePicker.last = picker; return picker
    }
    let settings = ScreenshotSettings.shared
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    settings.saveFolder = folder
    // An argument limits the run to one route.
    let only = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : nil

    for route in Route.allCases where only == nil || only == "\(route)" {
        print("after \(route)")
        let before = freed
        autoreleasepool {
            let left = capture(route, image: picture(), before: busyScreen)
            expect(left.finished, true, "\(route): the capture ended")
            expect(left.session == nil, true, "\(route): the session is released")
            checkQuiet(left, "\(route)")
            autoreleasepool { bombard(left) }
            // Longer than the hint's delay, for a timer left behind.
            wait(0.5)
            expect(left.view.hintView.isHidden, true, "\(route): no hint")
            if route == .share {
                // The menu and the chosen service still need the button.
                expect(left.anchor != nil && left.anchor?.window === left.window, true, "the button is still good")
                left.sheet?.sharingService(service, didShareItems: [])
                left.sheet = nil
                wait(1.2)
                CATransaction.flush()
                expect(ShareSheet.live.count, 0, "nothing kept once the service is done")
            }
            // The view is still held here; the screen's picture is not.
            CATransaction.flush()
            wait()
        }
        wait()
        expect(freed - before, 1, "\(route): the frozen screen is freed")
    }
    guard only == nil else { return }

    // The overlay itself goes once nothing outside holds it.
    for route in Route.allCases {
        weak var view: SelectionView?
        weak var window: OverlayWindow?
        autoreleasepool {
            let left = capture(route, image: picture())
            view = left.view
            window = left.window
            left.sheet?.sharingService(service, didShareItems: [])
            left.sheet = nil
        }
        wait(1.2)
        autoreleasepool { CATransaction.flush(); wait() }
        expect([view == nil, window == nil], [true, true], "\(route): view and window released")
    }

    // What happened: share, the capture goes, the pointer moves; and again.
    print("repeating")
    let before = freed
    var made = 0
    for round in 0..<40 {
        autoreleasepool {
            let route: Route = round % 4 == 3 ? Route.allCases[(round / 4) % 4] : .share
            let first = capture(route, image: picture())
            bombard(first)
            // A second share while the first service is still working.
            let second = capture(.share, image: picture())
            bombard(first)
            bombard(second)
            for left in [first, second] {
                left.sheet?.sharingService(service, didShareItems: [])
                left.sheet = nil
            }
            bombard(first)
            made += 2
        }
    }
    wait(1.5)
    autoreleasepool { CATransaction.flush(); wait() }
    expect(ShareSheet.live.count, 0, "nothing piles up")
    expect(freed - before, made, "every frozen screen freed")

    // The menu put away, then the capture ended.
    autoreleasepool {
        let left = capture(.cancel, image: picture()) { session in
            session.makeShare = { try OutputService().shareSheet($0, in: folder) }
            session.share()
            session.sharing?.close()
        }
        bombard(left)
        // Interrupted with the menu still open.
        let open = capture(.cancel, image: picture()) { session in
            session.makeShare = { try OutputService().shareSheet($0, in: folder) }
            session.share()
        }
        bombard(open)
        expect([left.session == nil, open.session == nil], [true, true], "released after the menu")
    }

    // The result panel closed while a service is still working.
    for result in [true, false] {
        weak var panel: ScrollResultPanel?
        var window: ResultWindow?
        var sheet: ShareSheet?
        autoreleasepool {
            let shot = Screenshot(image: picture(), scale: 1, rect: screen)
            var held: ScrollResultPanel? = ScrollResultPanel(shot: shot, screenFrame: screen, note: nil,
                                                             output: OutputService())
            panel = held
            window = held?.window
            held?.flow.press(.share)
            for _ in 0..<200 where held?.sharing == nil { wait() }
            sheet = held?.sharing
            sheet?.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: service)
            // Closing now would ask; the panel going is what matters here.
            held?.close(restoreFocus: false)
            held = nil
        }
        wait()
        expect(panel == nil, true, "the closed panel is released while the service works")
        if let window {
            window.sendEvent(mouse(.leftMouseDown, window))
            window.sendEvent(mouse(.leftMouseUp, window))
            window.sendEvent(key("\u{1B}", 53, window))
            _ = window.performKeyEquivalent(with: key("s", 1, window, .command))
        }
        if result { sheet?.sharingService(service, didShareItems: []) }
        else { sheet?.sharingService(service, didFailToShareItems: [], error: CocoaError(.fileNoSuchFile)) }
        expect(true, true, "the service reporting to a gone panel is harmless")
    }
    // Its files went to the app's temporary folder: take back only those.
    for url in shared { try? FileManager.default.removeItem(at: url) }
}

MainActor.assumeIsolated { run() }
try? FileManager.default.removeItem(at: folder)
print("\(checks) after-capture checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
