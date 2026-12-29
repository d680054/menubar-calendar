//
//  The capture screen's button hints and keys (scripts/test.sh): the real
//  CaptureSession and views with made-up pictures. No window is put on screen
//  and the clipboard is never touched.
//

import AppKit

var language = "en"
func screenshotText(_ zh: String, _ en: String) -> String { language == "en" ? en : zh }

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

@MainActor
func spin(_ time: TimeInterval) {
    let until = Date().addingTimeInterval(time)
    while Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
}

// MARK: Timing

func timing() {
    var hints = HintTimer<Int>()
    hints.pointer(over: 1, at: 10)
    expect([hints.shown == nil, hints.deadline == 10.3], [true, true], "waits")
    hints.tick(at: 10.29)
    expect(hints.shown, nil, "not early")
    hints.tick(at: 10.3)
    expect(hints.shown, 1, "after 0.3 s")
    hints.pointer(over: 1, at: 11)
    expect(hints.shown, 1, "stays while the pointer does")
    hints.pointer(over: 2, at: 12)
    expect(hints.shown, 2, "the neighbour at once")
    hints.pointer(over: nil, at: 13)
    expect([hints.shown == nil, hints.deadline == nil], [true, true], "hidden on leaving")
    hints.pointer(over: 3, at: 13.2)
    expect(hints.shown, 3, "at once across a small gap")
    hints.pointer(over: nil, at: 14)
    hints.pointer(over: 4, at: 15)
    expect([hints.shown == nil, hints.deadline == 15.3], [true, true], "waits again after a while away")
    hints.pointer(over: 5, at: 15.1)
    expect([hints.shown == nil, hints.deadline == 15.4], [true, true], "moving on before it showed starts over")
    hints.tick(at: 15.4)
    hints.dismiss()
    hints.pointer(over: 5, at: 16)
    hints.tick(at: 20)
    expect([hints.shown == nil, hints.deadline == nil], [true, true], "not again over the button just used")
    hints.pointer(over: 6, at: 20)
    expect([hints.shown == nil, hints.deadline == 20.3], [true, true], "after a click the next one waits")
}

// MARK: Names and keys

func words() {
    func zh(_ c: CaptureCommand) -> String { c.hint(chinese: true) }
    func en(_ c: CaptureCommand) -> String { c.hint(chinese: false) }
    expect([zh(.tool(.rectangle)), en(.tool(.arrow)), zh(.translate), zh(.save), zh(.copy)],
           ["矩形 (1)", "Arrow (4)", "翻译 (L)", "保存 (⌘S)", "复制 (↩)"], "as asked")
    expect([zh(.tool(.text)), en(.tool(.text))], ["Text (7)", "Text (7)"], "the text tool")
    expect([zh(.cancel), en(.undo), en(.pin), en(.ratioLock)],
           ["取消 (Esc)", "Undo (⌘Z)", "Pin to screen (T)", "Lock aspect ratio"], "the others")
    expect(CaptureCommand.ratioLock.hint(chinese: true, locked: true), "取消锁定比例", "locked")
    expect(CaptureCommand.scroll.hint(chinese: false, disabled: true),
           "Scrolling capture (S): not available once you have drawn", "why it is off")
    expect(CaptureCommand.scroll.hint(chinese: true, disabled: true), "滚动截图 (S)：已有标注时不可用", "in Chinese")
    expect(CaptureCommand.undo.hint(chinese: true, disabled: true), "撤销 (⌘Z)：还没有可撤销的内容", "undo")
    for command in CaptureCommand.all {
        expect([command.name(chinese: true).isEmpty, command.name(chinese: false).isEmpty], [false, false],
               "named: \(command)")
    }
    let labels = CaptureCommand.all.compactMap(\.keyLabel)
    expect(labels.count, CaptureCommand.all.count - 2, "all but Share and the lock have a key")
    expect(Set(labels).count, labels.count, "no key twice")
}

// MARK: The real capture screen

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
let page: CGImage = {
    let c = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for x in stride(from: 0, to: 1200, by: 7) {
        c.setFillColor(CGColor(gray: CGFloat(x % 70) / 70, alpha: 1))
        c.fill(CGRect(x: x, y: 0, width: 7, height: 800))
    }
    return c.makeImage()!
}()

@MainActor
final class Capture {
    let session: CaptureSession
    var outcome: CaptureSession.Outcome?
    var view: SelectionView { session.views[0] }

    init(_ selection: CGRect?, inset: CGFloat = 0) {
        session = CaptureSession(displays: [DisplayCapture(frame: screen, topInset: inset, image: page)],
                                 windows: [], primaryHeight: screen.height)
        session.options = FinishOptions()
        session.onFinish = { [unowned self] in outcome = $0 }
        if let selection { drag(selection.origin, CGPoint(x: selection.maxX, y: selection.maxY)) }
    }

    func drag(_ a: CGPoint, _ b: CGPoint) {
        session.mouseDown(at: a, display: 0)
        session.mouseDragged(to: b)
        session.mouseUp(at: b)
    }

    func middle(_ command: CaptureCommand) -> CGPoint {
        let frame = view.buttonFrame(command)!.button
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func hover(_ command: CaptureCommand) { view.hover(at: middle(command)) }

    var shownText: String? { view.hintView.isHidden ? nil : (view.hintView.subviews[0] as! NSTextField).stringValue }
}

func key(_ characters: String, code: UInt16 = 200, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters,
                     isARepeat: false, keyCode: code)!
}

/// Sends the key a command says it has.
@MainActor
func press(_ capture: Capture, _ command: CaptureCommand) {
    switch command.key {
    case .plain(let c): capture.view.keyDown(with: key(c))
    case .command(let c): _ = capture.view.performKeyEquivalent(with: key(c, .command))
    case .escape: capture.view.keyDown(with: key("\u{1B}", code: 53))
    case .enter: capture.view.keyDown(with: key("\r", code: 36))
    case nil: break
    }
}

/// Every key a hint shows does what its button does.
@MainActor
func keys() {
    let area = CGRect(x: 200, y: 250, width: 500, height: 300)
    for command in CaptureCommand.all {
        let capture = Capture(area)
        let session = capture.session
        switch command {
        case .tool(let tool):
            press(capture, command)
            expect(session.drawing.tool, tool, "key of \(tool)")
        case .undo:
            session.choose(.rectangle)
            capture.drag(CGPoint(x: 250, y: 300), CGPoint(x: 350, y: 380))
            expect(session.drawing.hasMarks, true, "something to undo")
            press(capture, command)
            expect(session.drawing.hasMarks, false, "⌘Z undoes")
        case .ratioLock, .share:
            break
        default:
            press(capture, command)
            let got: String
            switch capture.outcome {
            case .cancelled: got = "cancel"
            case .recognize: got = "recognize"
            case .translate: got = "translate"
            case .preview: got = "preview"
            case .scroll: got = "scroll"
            case .save: got = "save"
            case .copy: got = "copy"
            case .pin: got = "pin"
            default: got = "nothing"
            }
            expect(got, "\(command)", "key of \(command)")
        }
    }
}

/// Over every button, for selections in the middle, at each edge and corner,
/// and over the whole display.
@MainActor
func placement() {
    var selections: [(String, CGRect)] = [("middle", CGRect(x: 300, y: 300, width: 400, height: 250)),
                                          ("full", screen)]
    for (name, x, y) in [("left", 0, 300), ("right", 900, 300), ("bottom", 400, 0), ("top", 400, 650),
                         ("bottom left", 0, 0), ("bottom right", 1100, 0), ("top left", 0, 700),
                         ("top right", 1100, 700)] {
        selections.append((name, CGRect(x: x, y: y, width: name.count > 6 ? 100 : 300, height: name.count > 6 ? 100 : 150)))
    }
    selections.append(("wide at the bottom", CGRect(x: 0, y: 0, width: 1200, height: 60)))
    selections.append(("wide at the top", CGRect(x: 0, y: 740, width: 1200, height: 60)))
    for (name, area) in selections {
        for tool in [MarkTool.select, .rectangle, .highlight] {
            for chinese in [false, true] {
                language = chinese ? "zh" : "en"
                let capture = Capture(area, inset: 32)
                // With a tool the style popover is up as well.
                if tool != .select { capture.session.choose(tool) }
                let view = capture.view
                let popover = view.subviews.first { $0 is StylePopover }!
                let label = view.subviews.first { $0 is SizeLabel }!
                capture.hover(.tool(.rectangle))
                spin(0.32)
                for command in CaptureCommand.all {
                    capture.hover(command)
                    let what = "\(name), \(tool), \(command)\(chinese ? " zh" : "")"
                    guard !view.hintView.isHidden else {
                        expect(true, false, "shown: \(what)")
                        continue
                    }
                    let hint = view.hintView.frame
                    expect(CGRect(x: 0, y: 0, width: 1200, height: 768).contains(hint), true, "on the display: \(what) \(hint)")
                    expect(hint.intersects(view.buttonFrame(command)!.button), false, "clear of the button: \(what)")
                    expect(!popover.isHidden && hint.intersects(popover.frame), false, "clear of the popover: \(what)")
                    expect(hint.intersects(label.frame), false, "clear of the size label: \(what)")
                }
            }
        }
    }
    language = "en"
    // Below the toolbar when there is room, above when there is not.
    let room = Capture(CGRect(x: 300, y: 300, width: 400, height: 250))
    room.hover(.copy); spin(0.32)
    expect(room.view.hintView.frame.maxY < room.view.buttonFrame(.copy)!.bar.minY, true, "below")
    let none = Capture(screen)
    none.hover(.copy); spin(0.32)
    let bar = none.view.buttonFrame(.copy)!.bar
    expect(bar.minY < 20 ? none.view.hintView.frame.minY > bar.maxY : none.view.hintView.frame.maxY < bar.minY,
           true, "above when there is no room below")
}

@MainActor
func behaviour() {
    let area = CGRect(x: 200, y: 250, width: 500, height: 300)
    var capture = Capture(area)
    capture.hover(.translate)
    expect(capture.shownText, nil, "not at once")
    spin(0.15)
    expect(capture.shownText, nil, "not before 0.3 s")
    spin(0.25)
    expect(capture.shownText, "Translate (L)", "then it shows")
    capture.hover(.preview)
    expect(capture.shownText, "Open in Preview (P)", "the neighbour at once")
    expect(capture.view.subviews.filter { $0 is HintView }.count, 1, "one hint")
    expect([capture.view.hintView.hitTest(capture.view.hintView.frame.origin) == nil,
            capture.view.hintView.acceptsFirstResponder], [true, false], "takes neither mouse nor focus")
    capture.view.hover(at: CGPoint(x: 100, y: 100))
    expect(capture.shownText, nil, "hidden on leaving")

    // A key, and a click the way it reaches the overlay's window.
    capture.hover(.translate); spin(0.4)
    capture.view.keyDown(with: key("1"))
    expect(capture.shownText, nil, "hidden by a key")
    capture.hover(.translate); spin(0.4)
    expect(capture.shownText, nil, "and stays so over the same button")
    let window = OverlayWindow(frame: screen, view: capture.view)
    capture.hover(.save); spin(0.4)
    expect(capture.shownText, "Save (⌘S)", "shown")
    window.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: capture.middle(.save), modifierFlags: [],
                                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                        eventNumber: 0, clickCount: 1, pressure: 1)!)
    expect(capture.shownText, nil, "hidden by a click")
    expect(window.allowsToolTipsWhenApplicationIsInactive, false, "the system would show none here")

    // What is off says why.
    capture = Capture(area)
    capture.hover(.undo); spin(0.4)
    expect(capture.shownText, "Undo (⌘Z): nothing to undo yet", "disabled undo")
    capture.session.choose(.rectangle)
    capture.drag(CGPoint(x: 250, y: 300), CGPoint(x: 350, y: 380))
    capture.hover(.scroll)
    expect(capture.shownText, "Scrolling capture (S): not available once you have drawn", "disabled scrolling")

    // It ends with the capture, a pending one too.
    for shown in [true, false] {
        capture = Capture(area)
        capture.hover(.scroll)
        if shown { spin(0.4) }
        capture.session.startScrolling()
        spin(0.4)
        if case .scroll = capture.outcome {} else { expect(true, false, "scrolling starts") }
        expect(capture.shownText, nil, shown ? "gone for scrolling capture" : "a waiting one never comes")
    }
}

/// The hint is over the frozen picture, never in an output.
@MainActor
func images() {
    func bytes(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    for area in [CGRect(x: 200, y: 250, width: 500, height: 300), screen] {
        func shot(hint: Bool) -> Data {
            let capture = Capture(area)
            if hint {
                capture.hover(.pin); spin(0.4)
                expect(capture.shownText != nil, true, "hint up")
                if area == screen {
                    expect(capture.view.hintView.frame.intersects(area), true, "and inside the selection")
                }
            }
            capture.session.copy()
            guard case .copy(let shot) = capture.outcome else { return Data() }
            return bytes(shot.image)
        }
        let plain = shot(hint: false), hinted = shot(hint: true)
        expect([plain.isEmpty, plain == hinted], [false, true], "the same picture with and without a hint")
    }
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    timing()
    words()
    keys()
    placement()
    behaviour()
    images()
}

print("\(checks) hint checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
