//
//  Every route out of a capture, driving the real CaptureSession with made-up
//  pictures (scripts/test.sh). No window is put on screen, the clipboard is a
//  private one and files go to a temporary folder.
//

import AppKit
import ImageIO

func screenshotText(_ zh: String, _ en: String) -> String { en }

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("capture-route-\(getpid())")

struct Pixels {
    let width, height: Int
    var bytes: [UInt8]
    init(_ image: CGImage) {
        width = image.width
        height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        data.withUnsafeMutableBytes {
            let c = CGContext(data: $0.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                              bytesPerRow: image.width * 4, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        bytes = data
    }
    /// The secrets are strongly coloured and everything else is grey.
    var coloured: Int {
        stride(from: 0, to: bytes.count, by: 4).filter {
            let r = Int(bytes[$0]), g = Int(bytes[$0 + 1]), b = Int(bytes[$0 + 2])
            return max(r, g, b) - min(r, g, b) > 24 && bytes[$0 + 3] > 0
        }.count
    }
}

func decoded(_ data: Data?) -> CGImage? {
    guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// `draw` works in pixels from the top left.
func picture(_ width: Int, _ height: Int, background: CGColor?, _ draw: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if let background {
        c.setFillColor(background)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 1, y: -1)
    draw(c)
    return c.makeImage()!
}

/// Coloured stripes, one pixel each, filling `rect`.
func secret(_ c: CGContext, _ rect: CGRect, alpha: CGFloat = 1) {
    for x in Int(rect.minX)..<Int(rect.maxX) {
        c.setFillColor(CGColor(srgbRed: x % 2 == 0 ? 1 : 0, green: x % 3 == 0 ? 1 : 0.2, blue: x % 2 == 0 ? 0 : 1, alpha: alpha))
        c.fill(CGRect(x: CGFloat(x), y: rect.minY, width: 1, height: rect.height))
    }
}

let screen = CGRect(x: 0, y: 0, width: 400, height: 300)
let white = CGColor(gray: 1, alpha: 1)

enum Route: String, CaseIterable { case copy, save, pin, text, translate, preview }

@MainActor
func start(_ image: CGImage, windows: [WindowInfo] = [], windowImages: [CGImage] = [],
           options: FinishOptions) -> (CaptureSession, () -> CaptureSession.Outcome?) {
    let session = CaptureSession(displays: [DisplayCapture(frame: screen, topInset: 0, image: image)],
                                 windows: windows, primaryHeight: screen.height)
    session.options = options
    session.captureWindows = { chosen, _, done in done(Array(windowImages.prefix(chosen.count))) }
    var outcome: CaptureSession.Outcome?
    session.onFinish = { outcome = $0 }
    return (session, { outcome })
}

@MainActor
func drag(_ session: CaptureSession, from a: CGPoint, to b: CGPoint) {
    session.mouseDown(at: a, display: 0)
    session.mouseDragged(to: b)
    session.mouseUp(at: b)
}

@MainActor
func finish(_ session: CaptureSession, _ route: Route, _ outcome: () -> CaptureSession.Outcome?) -> Screenshot? {
    switch route {
    case .copy: session.copy()
    case .save: session.save()
    case .pin: session.pin()
    case .text: session.recognizeText()
    case .translate: session.translate()
    case .preview: session.openInPreview()
    }
    switch outcome() {
    case .copy(let shot), .save(let shot), .pin(let shot), .recognize(let shot), .translate(let shot), .preview(let shot): return shot
    default: return nil
    }
}

/// Everything that leaves the app for one finished capture.
@MainActor
func outputs(_ shot: Screenshot, _ route: Route) -> [(String, CGImage)] {
    let output = OutputService(), settings = ScreenshotSettings.shared
    var result = [("image", shot.image)]
    if let source = shot.textSource { result.append(("text input", source)) }
    func copied(_ shot: Screenshot, _ name: String) {
        let board = NSPasteboard(name: NSPasteboard.Name("capture-route-\(getpid())"))
        output.copy(shot, to: board)
        if let image = decoded(board.data(forType: .png)) { result.append((name, image)) }
        board.releaseGlobally()
    }
    func saved(_ shot: Screenshot, _ name: String) {
        for format in ImageFormat.allCases {
            settings.format = format
            output.save(shot) { url in
                if let url, let image = decoded(try? Data(contentsOf: url)) { result.append(("\(name) \(format)", image)) }
            }
        }
    }
    switch route {
    case .copy: copied(shot, "clipboard")
    case .save: saved(shot, "file")
    case .preview:
        for format in ImageFormat.allCases {
            settings.format = format
            if let url = try? output.writeForPreview(shot, in: folder.appendingPathComponent("preview")),
               let image = decoded(try? Data(contentsOf: url)) { result.append(("preview \(format)", image)) }
        }
    case .pin:
        PinController.shared.onCopy = { copied($0, "pin copy") }
        PinController.shared.onSave = { saved($0, "pin save") }
        let panel = PinController.shared.pin(shot, show: false)
        let view = panel.contentView as! PinView
        result.append(("pin", view.image))
        view.onCopy?()
        view.onSave?()
        PinController.shared.closeAll()
    case .text, .translate: break
    }
    return result
}

/// How many outputs each route gives.
let counts: [Route: Int] = [.copy: 2, .save: 3, .pin: 5, .text: 2, .translate: 2, .preview: 3]

@MainActor
func run() {
    let settings = ScreenshotSettings.shared
    settings.saveFolder = folder
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    // A file name rule stored by an earlier version changes nothing.
    UserDefaults.standard.set("mine-{scale}", forKey: "screenshot.fileNameRule")
    let named = Screenshot(image: picture(20, 20, background: white) { _ in }, scale: 1, rect: .zero)
    var files: [URL?] = []
    for _ in 0..<2 { OutputService().save(named) { files.append($0) } }
    files.append(try? OutputService().writeForPreview(named, in: folder.appendingPathComponent("preview")))
    let pattern = #"^Screenshot_\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d(-2)?\.(png|jpg)$"#
    for file in files {
        let name = file?.lastPathComponent ?? "<none>"
        expect(name.range(of: pattern, options: .regularExpression) != nil, true,
               "stored rule ignored: \(name)")
    }
    expect(Set(files.compactMap { $0 }).count, 3, "nothing overwritten")
    UserDefaults.standard.removeObject(forKey: "screenshot.fileNameRule")

    // An area, at 1x and 2x, with the cover dragged between pixels.
    for scale in [1, 2] {
        let s = CGFloat(scale)
        // The secret in image pixels, and the cover in points from the top
        // left: its edges fall inside the outermost secret pixels.
        let hidden = scale == 1 ? CGRect(x: 100, y: 80, width: 120, height: 60)
                                : CGRect(x: 201, y: 161, width: 239, height: 119)
        let from = scale == 1 ? CGPoint(x: 100.4, y: 80.6) : CGPoint(x: 100.7, y: 80.8)
        let to = scale == 1 ? CGPoint(x: 219.6, y: 139.3) : CGPoint(x: 219.7, y: 139.6)
        let image = picture(400 * scale, 300 * scale, background: white) { secret($0, hidden) }
        for margin in [false, true] {
            var options = FinishOptions()
            options.margin = margin
            for route in Route.allCases {
                for covered in [true, false] {
                    let (session, outcome) = start(image, options: options)
                    drag(session, from: CGPoint(x: 60, y: 260), to: CGPoint(x: 260, y: 120))
                    if covered {
                        session.choose(.cover)
                        drag(session, from: CGPoint(x: from.x, y: 300 - from.y), to: CGPoint(x: to.x, y: 300 - to.y))
                        expect(session.drawing.marks.map(\.tool), [.cover], "\(scale)x cover drawn")
                    }
                    guard let shot = finish(session, route, outcome) else {
                        expect(true, false, "\(scale)x \(route) finishes")
                        continue
                    }
                    let all = outputs(shot, route)
                    let name = "\(scale)x \(route)\(margin ? " margin" : "")"
                    expect(all.count, counts[route]!, "\(name): every output produced")
                    for (what, result) in all {
                        // With a margin the text input is still the bare content.
                        let count = Pixels(result).coloured
                        if covered { expect(count, 0, "\(name) \(what): no covered pixel survives") }
                        else { expect(count > 1000, true, "\(name) \(what): control sees the secret (\(count))") }
                    }
                }
            }
        }
        _ = s
    }

    // One window and two, translucent, with shadow, on transparent and white.
    let first = CGRect(x: 40, y: 40, width: 160, height: 140), second = CGRect(x: 220, y: 60, width: 140, height: 120)
    for scale in [1, 2] {
        let s = CGFloat(scale)
        func pixels(_ r: CGRect) -> CGRect { r.applying(CGAffineTransform(scaleX: s, y: s)) }
        let image = picture(400 * scale, 300 * scale, background: white) {
            secret($0, pixels(first.insetBy(dx: 30, dy: 30)))
            secret($0, pixels(second.insetBy(dx: 30, dy: 30)))
        }
        // Each window alone is half clear, secret and all.
        let windowImages = [first, second].map { window in
            picture(Int(window.width) * scale, Int(window.height) * scale, background: nil) {
                $0.setFillColor(CGColor(gray: 0.9, alpha: 0.6))
                $0.fill(pixels(CGRect(origin: .zero, size: window.size)))
                secret($0, pixels(CGRect(origin: .zero, size: window.size).insetBy(dx: 30, dy: 30)), alpha: 0.6)
            }
        }
        let infos = [WindowInfo(frame: first, layer: 0, alpha: 1, id: 1), WindowInfo(frame: second, layer: 0, alpha: 1, id: 2)]
        for count in [1, 2] {
            for transparent in [true, false] {
                for route in Route.allCases {
                    for covered in [true, false] {
                        var options = FinishOptions()
                        options.windowShadow = true
                        options.transparent = transparent
                        let (session, outcome) = start(image, windows: infos, windowImages: windowImages, options: options)
                        // Points from the bottom left.
                        func up(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: 300 - y) }
                        session.mouseDown(at: up(50, 50), display: 0)
                        session.mouseUp(at: up(50, 50))
                        if count == 2 {
                            session.mouseDown(at: up(340, 70), display: 0, shift: true)
                            session.mouseUp(at: up(340, 70), shift: true)
                        }
                        expect(session.windowSelection?.windows.count, count, "windows picked")
                        if covered {
                            session.choose(.cover)
                            drag(session, from: up(69.6, 69.6), to: up(170.4, 150.4))
                            if count == 2 { drag(session, from: up(249.6, 89.6), to: up(330.4, 150.4)) }
                            expect(session.drawing.marks.count, count, "covers drawn")
                        }
                        guard let shot = finish(session, route, outcome) else {
                            expect(true, false, "window \(route) finishes")
                            continue
                        }
                        let name = "\(scale)x \(count) window \(route)\(transparent ? "" : " on white")"
                        let all = outputs(shot, route)
                        expect(all.count, counts[route]!, "\(name): every output produced")
                        for (what, result) in all {
                            let seen = Pixels(result).coloured
                            if covered { expect(seen, 0, "\(name) \(what): no covered pixel survives") }
                            else { expect(seen > 1000, true, "\(name) \(what): control sees the secret (\(seen))") }
                        }
                    }
                }
            }
        }
    }

    // Covered text is not recognised.
    let page = picture(800, 600, background: white) { c in
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        for (text, y) in [("password hunter2 secret", 200), ("public notice board", 320)] {
            NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black])
                .draw(at: CGPoint(x: 130, y: CGFloat(y)))
        }
        NSGraphicsContext.current = nil
    }
    for covered in [true, false] {
        let (session, outcome) = start(page, options: FinishOptions())
        drag(session, from: CGPoint(x: 20, y: 280), to: CGPoint(x: 380, y: 60))
        if covered {
            session.choose(.cover)
            drag(session, from: CGPoint(x: 55, y: 205), to: CGPoint(x: 320, y: 170))
        }
        guard let source = finish(session, .text, outcome)?.textSource else {
            expect(true, false, "text input")
            continue
        }
        let read = ((try? TextRecognizer.text(in: source, using: TextRecognizer.request())) ?? "<failed>").lowercased()
        expect(["password", "hunter", "secret"].contains { read.contains($0) }, !covered,
               covered ? "covered text is not recognised (\(read))" : "control: readable without the cover (\(read))")
        expect(read.contains("public notice board"), true, "other text still read (\(read))")
    }

    // The cover keeps its own colour, black to begin with.
    var state = DrawingState()
    state.choose(.cover)
    expect(state.style(for: .cover).color, .black, "cover starts black")
    state.setColor(.blue)
    expect([state.coverColor, state.color], [.blue, .red], "cover colour is its own")
    state.choose(.rectangle)
    state.setColor(.green)
    expect([state.coverColor, state.color], [.blue, .green], "other tools keep theirs")

    try? FileManager.default.removeItem(at: folder)
}

/// The countdown, with short ticks and no window shown.
@MainActor
func runTimed() {
    var fired = 0, cancelled = 0
    func countdown(_ seconds: Int = 3) -> CaptureCountdown {
        CaptureCountdown(seconds: seconds, hint: "", visibleFrame: screen, interval: 0.02,
                         fire: { fired += 1 }, cancelled: { cancelled += 1 })
    }
    func spin(_ time: TimeInterval, mode: RunLoop.Mode = .default) {
        let until = Date().addingTimeInterval(time)
        while Date() < until { RunLoop.main.run(mode: mode, before: until) }
    }
    var timer = countdown()
    timer.start(show: false)
    spin(0.03)
    expect([fired, timer.remaining > 0 ? 1 : 0], [0, 1], "not before zero")
    spin(0.2)
    expect([fired, cancelled, timer.running ? 1 : 0], [1, 0, 0], "fires once")
    expect(timer.panel.isVisible, false, "the window is gone at zero")

    // As while a menu is open.
    fired = 0
    timer = countdown()
    timer.start(show: false)
    spin(0.3, mode: .eventTracking)
    expect(fired, 1, "counts while menus are tracked")

    fired = 0
    timer = countdown()
    timer.start(show: false)
    timer.cancel()
    timer.cancel()
    spin(0.2)
    expect([fired, cancelled], [0, 1], "cancelled once, never fires")

    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                 NSWorkspace.sessionDidResignActiveNotification] {
        cancelled = 0
        timer = countdown()
        timer.start(show: false)
        workspace.post(name: name, object: nil)
        spin(0.2)
        expect([fired, cancelled], [0, 1], "\(name.rawValue) cancels")
    }

    expect([timer.panel.ignoresMouseEvents, timer.panel.canBecomeKey], [true, false], "ignores mouse, never key")
    let top = countdown().panel.frame
    expect([top.midX, screen.maxY - top.maxY], [screen.midX, 12], "top centre")

    typealias T = TimedCapture
    expect(T.action(counting: true, busy: false, permitted: true), .cancel, "again cancels")
    expect(T.action(counting: false, busy: true, permitted: true), .ignore, "not during a capture")
    expect(T.action(counting: false, busy: false, permitted: false), .askPermission, "permission first")
    expect(T.action(counting: false, busy: false, permitted: true), .start, "starts")

    let defaults = UserDefaults(suiteName: "capture-route-timed-\(getpid())")!
    let settings = ScreenshotSettings(defaults: defaults)
    expect([settings.timedShortcut == nil, settings.timedDelay == 5], [true, true], "no shortcut, 5 s")
    let key = Shortcut(keyCode: 1, modifiers: Shortcut.command | Shortcut.control, key: "S")
    settings.timedShortcut = key
    settings.timedDelay = 10
    expect([settings.timedShortcut == key, settings.timedDelay == 10], [true, true], "stored")
    settings.timedShortcut = nil
    expect(settings.timedShortcut == nil, true, "cleared")
    defaults.removePersistentDomain(forName: "capture-route-timed-\(getpid())")
    expect(Shortcut.standard.sameKeys(as: Shortcut(keyCode: 0, modifiers: Shortcut.control | Shortcut.command, key: "a")), true, "same keys")
    expect([Shortcut.standard.sameKeys(as: key), Shortcut.standard.sameKeys(as: nil)], [false, false], "different keys")
}

/// The first state of a capture, rendered off screen.
@MainActor
func runWaiting() {
    let still = CGPoint(x: 100, y: 100), window = WindowInfo(frame: CGRect(x: 40, y: 140, width: 160, height: 140), layer: 0, alpha: 1, id: 1)
    var real = still, taps = 0
    let image = picture(800, 600, background: white) { _ in }
    let other = CGRect(x: 400, y: 0, width: 400, height: 300)
    func session() -> (CaptureSession, () -> CaptureSession.Outcome?) {
        real = still
        let session = CaptureSession(
            displays: [DisplayCapture(frame: screen, topInset: 24, image: image), DisplayCapture(frame: other, topInset: 0, image: image)],
            windows: [window], primaryHeight: screen.height,
            lastRegion: nil)
        session.pointerLocation = { real }
        session.onHaptic = { taps += 1 }
        var outcome: CaptureSession.Outcome?
        session.onFinish = { outcome = $0 }
        session.waitForMovement(at: still, display: 0)
        return (session, { outcome })
    }
    /// Grey levels of everything a display's view shows.
    func shades(_ session: CaptureSession, _ display: Int) -> Set<UInt8> {
        let view = session.views[display]
        // A window that is never shown, so the layers are put together.
        let window = view.window ?? NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300),
                                             styleMask: [.borderless], backing: .buffered, defer: false)
        if view.window == nil { window.contentView = view }
        window.layoutIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        let c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 1600, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        view.layer!.render(in: c)
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        return Set((0..<(400 * 300)).map { bytes[$0 * 4] })
    }
    func controls(_ session: CaptureSession) -> Int {
        session.views.flatMap(\.subviews).filter { ($0 is CaptureToolbar || $0 is SizeLabel || $0 is MagnifierView) && !$0.isHidden }.count
    }

    var (s, outcome) = session()
    for display in 0...1 {
        let found = shades(s, display)
        expect(found.count == 1 && found.first! > 140 && found.first! < 165, true, "display \(display) evenly dimmed (\(found))")
    }
    expect([s.hover == nil, s.magnifierTarget == nil], [true, true], "no highlight, no magnifier")
    expect(controls(s), 0, "no toolbar, size label or magnifier")
    // Events the system sends with the pointer still.
    s.pointerMoved(to: still, display: 0)
    s.pointerMoved(to: CGPoint(x: 100.3, y: 100), display: 0)
    s.shiftChanged(true)
    s.shiftChanged(false)
    s.copyColor()
    s.selectLastRegion()
    expect([s.state.isWaitingForMovement, s.hover == nil, s.copiedColor == nil, taps == 0], [true, true, true, true],
           "synthetic events, Shift, C and R without a region change nothing")
    real = CGPoint(x: 101, y: 100)
    s.pointerMoved(to: real, display: 0)
    expect([s.state.isWaitingForMovement, s.hover != nil, s.magnifierTarget != nil, taps == 1], [false, true, true, true],
           "1 pixel: the window is highlighted")
    expect(shades(s, 0).count > 1, true, "no longer even")

    (s, outcome) = session()
    real = CGPoint(x: 500, y: 100)
    s.pointerMoved(to: real, display: 1)
    expect([s.state.isWaitingForMovement, s.magnifierTarget?.display == 1], [false, true], "movement on the other display")

    (s, outcome) = session()
    s.mouseDown(at: still, display: 0)
    expect([s.state.isWaitingForMovement, s.hover != nil], [false, true], "press: as today")
    s.mouseUp(at: still)
    expect(s.windowSelection?.windows.map(\.id), [1], "click without movement picks the window")
    s.secondaryClick(at: still, display: 0)
    expect([s.state.rect == nil, s.state.isWaitingForMovement, s.hover != nil], [true, false, true],
           "clearing returns to hovering, not to grey")
    s.mouseDown(at: still, display: 0)
    s.mouseUp(at: still)
    s.copy()
    if case .copy(let shot) = outcome() {
        expect(Pixels(shot.image).bytes[0], 255, "the dim is not in the output")
    } else { expect(true, false, "copy") }

    (s, outcome) = session()
    s.mouseDown(at: still, display: 0)
    s.mouseDragged(to: CGPoint(x: 200, y: 180))
    s.mouseUp(at: CGPoint(x: 200, y: 180))
    expect(s.state.rect, CGRect(x: 100, y: 100, width: 100, height: 80), "drag without movement first")

    (s, outcome) = session()
    s.selectFullDisplay()
    expect([s.state.rect == screen, s.state.isWaitingForMovement], [true, false], "F at once")
    (s, outcome) = session()
    s.escape()
    if case .cancelled = outcome() { expect(true, true, "Esc") } else { expect(true, false, "Esc") }
    (s, outcome) = session()
    s.secondaryClick(at: still, display: 0)
    if case .cancelled = outcome() { expect(true, true, "right-click") } else { expect(true, false, "right-click") }
}

MainActor.assumeIsolated { run(); runTimed(); runWaiting() }
print("\(checks) route checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
