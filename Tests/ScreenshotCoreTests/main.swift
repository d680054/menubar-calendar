//
//  Assertion runner for Sources/ScreenshotCore (run with scripts/test.sh).
//

import AppKit
import CoreGraphics
import ImageIO

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

typealias G = SelectionGeometry

// Primary 1440×900, a 1x display to the left (taller) and one above.
let primary = r(0, 0, 1440, 900)
let left = r(-1920, -100, 1920, 1080)
let above = r(100, 900, 1280, 720)

// View-local
expect(G.viewLocal(r(10, 20, 5, 5), screenFrame: primary), r(10, 20, 5, 5), "local primary")
expect(G.viewLocal(r(-1900, -90, 5, 5), screenFrame: left), r(20, 10, 5, 5), "local left")
expect(G.viewLocal(r(110, 910, 5, 5), screenFrame: above), r(10, 10, 5, 5), "local above")

// Top-left CG flip uses the primary height
expect(G.flipped(primary, primaryHeight: 900), primary, "flip primary")
expect(G.flipped(left, primaryHeight: 900), r(-1920, -80, 1920, 1080), "flip left")
expect(G.flipped(above, primaryHeight: 900), r(100, -720, 1280, 720), "flip above")
expect(G.flipped(G.flipped(above, primaryHeight: 900), primaryHeight: 900), above, "flip round trip")
expect(G.flipped(CGPoint(x: -5, y: 950), primaryHeight: 900), CGPoint(x: -5, y: -50), "flip point")

// Pixel crop: 2x primary, 1x left, 2x above
expect(G.pixelScale(imageWidth: 2880, screenWidth: 1440), 2, "scale 2x")
expect(G.pixelScale(imageWidth: 1920, screenWidth: 1920), 1, "scale 1x")
expect(G.pixelCrop(r(10, 20, 100, 50), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(20, 1660, 200, 100), "crop 2x")
expect(G.pixelCrop(r(-1900, -90, 100, 50), screenFrame: left, imageWidth: 1920, imageHeight: 1080),
       r(20, 1020, 100, 50), "crop 1x left")
expect(G.pixelCrop(r(100, 1570, 40, 50), screenFrame: above, imageWidth: 2560, imageHeight: 1440),
       r(0, 0, 80, 100), "crop above, top edge")
expect(G.pixelCrop(r(10.3, 20.3, 100.2, 50.2), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(20, 1659, 201, 101), "crop rounds outward")
expect(G.pixelCrop(r(10.25, 20, 100, 50), screenFrame: left.offsetBy(dx: 1920, dy: 100),
                   imageWidth: 1920, imageHeight: 1080),
       r(10, 1010, 101, 50), "crop rounds outward 1x")
expect(G.pixelCrop(r(-50, -50, 2000, 2000), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(0, 0, 2880, 1800), "crop clamps")
expect(G.pixelCrop(r(5000, 0, 10, 10), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       nil, "crop outside")
// Non-integer scale (scaled display mode)
expect(G.pixelCrop(r(0, 0, 1440, 900), screenFrame: primary, imageWidth: 2160, imageHeight: 1350),
       r(0, 0, 2160, 1350), "crop 1.5x full")

// Toolbar placement
let bar = CGSize(width: 132, height: 40)
let bounds = r(0, 0, 1440, 900)
expect(G.toolbarOrigin(selection: r(200, 200, 400, 300), toolbar: bar, container: bounds),
       CGPoint(x: 468, y: 152), "toolbar below")
expect(G.toolbarOrigin(selection: r(0, 10, 50, 300), toolbar: bar, container: bounds),
       CGPoint(x: 0, y: 318), "toolbar above, clamped")
expect(G.toolbarOrigin(selection: r(0, 0, 1440, 900), toolbar: bar, container: bounds),
       CGPoint(x: 1308, y: 8), "toolbar inside")

// Window picking
let windows = [
    WindowInfo(frame: r(0, 0, 500, 500), layer: 25, alpha: 1),
    WindowInfo(frame: r(0, 0, 500, 500), layer: 0, alpha: 0),
    WindowInfo(frame: r(40, 40, 10, 10), layer: 0, alpha: 1),
    WindowInfo(frame: r(30, 30, 100, 100), layer: 0, alpha: 1),
    WindowInfo(frame: r(-100, 0, 400, 400), layer: 0, alpha: 1)
]
let cgPrimary = r(0, 0, 1440, 900)
expect(WindowPicking.window(at: CGPoint(x: 45, y: 45), in: windows, display: cgPrimary),
       r(30, 30, 100, 100), "front-most pickable")
expect(WindowPicking.window(at: CGPoint(x: 200, y: 200), in: windows, display: cgPrimary),
       r(0, 0, 300, 400), "clipped to display")
expect(WindowPicking.window(at: CGPoint(x: 800, y: 800), in: windows, display: cgPrimary),
       nil, "no window")

// Shortcut
expect(Shortcut.standard.displayString, "⌃⌘A", "default shortcut")
expect(Shortcut.standard.isAllowed, true, "default allowed")
expect(Shortcut(keyCode: 0, modifiers: Shortcut.option | Shortcut.shift, key: "A").isAllowed,
       false, "option+shift rejected")
expect(Shortcut(keyCode: 0, modifiers: 0, key: "A").isAllowed, false, "bare key rejected")
expect(Shortcut(keyCode: 96, modifiers: 0, key: "F5").isAllowed, true, "function key")

// Settings
let suite = "screenshot-tests-\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!
let settings = ScreenshotSettings(defaults: defaults)
expect(settings.shortcut, .standard, "shortcut default")
expect(settings.format, .jpg, "format default")
expect(settings.saveFolder, nil, "folder default")
settings.shortcut = nil
expect(settings.shortcut, nil, "cleared shortcut stays cleared")
let custom = Shortcut(keyCode: 1, modifiers: Shortcut.command, key: "S")
settings.shortcut = custom
settings.format = .png
settings.saveFolder = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
expect(settings.shortcut, custom, "shortcut stored")
expect(settings.format, .png, "format stored")
expect(settings.saveFolder?.path, "/tmp/shots", "folder stored")
settings.saveFolder = nil
expect(settings.saveFolder, nil, "folder cleared")
defaults.removePersistentDomain(forName: suite)

// File names
expect(FileNameRule.baseName(for: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!),
       "Screenshot_1970-01-01_00-00-00", "base name")
let taken: Set<String> = ["a.png", "a-2.png"]
expect(FileNameRule.unusedURL(in: URL(fileURLWithPath: "/x"), baseName: "a", ext: "png",
                              exists: { taken.contains($0.lastPathComponent) }).lastPathComponent,
       "a-3.png", "no overwrite")

// Export keeps pixels and carries DPI
let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
context.fill(r(0, 0, 200, 100))
let image = context.makeImage()!
for format in ImageFormat.allCases {
    for scale in [CGFloat(1), 2] {
        let data = ImageExport.data(image, format: format, scale: scale)!
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        let tag = "\(format.rawValue) \(scale)x"
        expect(info[kCGImagePropertyPixelWidth] as! Int, 200, "\(tag) width")
        expect(info[kCGImagePropertyPixelHeight] as! Int, 100, "\(tag) height")
        expect((info[kCGImagePropertyDPIWidth] as! Double).rounded(), Double(72 * scale), "\(tag) dpi")
    }
}

// ---- Selection state ----

let hd = DisplayGeometry(frame: primary, pixel: 0.5)          // 2x
let one = DisplayGeometry(frame: left, pixel: 1)              // 1x, left of primary
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func dv(_ x: CGFloat, _ y: CGFloat) -> CGVector { CGVector(dx: x, dy: y) }

// Hit testing
let box = r(100, 100, 200, 100)
expect(SelectionMath.hit(pt(95, 205), rect: box), .handle(.topLeft), "corner outside")
expect(SelectionMath.hit(pt(105, 105), rect: box), .handle(.bottomLeft), "corner wins over edges")
expect(SelectionMath.hit(pt(200, 205), rect: box), .handle(.top), "edge")
expect(SelectionMath.hit(pt(304, 150), rect: box), .handle(.right), "edge outside")
expect(SelectionMath.hit(pt(200, 150), rect: box), .inside, "interior")
expect(SelectionMath.hit(pt(310, 150), rect: box), .outside, "outside")
expect(SelectionMath.hit(pt(105, 105), rect: r(100, 100, 10, 10)), .inside, "tiny selection movable")
expect(SelectionMath.hit(pt(100.5, 100.5), rect: r(100, 100, 1, 1)), .inside, "1pt selection movable")
expect(SelectionMath.hit(pt(95, 95), rect: r(100, 100, 1, 1)), .handle(.bottomLeft), "1pt handle outside")

// Move and nudge
expect(SelectionMath.move(box, by: dv(-500, 5000), on: hd), r(0, 800, 200, 100), "move clamps, keeps size")
expect(SelectionMath.move(box, by: dv(0.3, 0.3), on: hd), r(100.5, 100.5, 200, 100), "move snaps to pixel")

// Free resize
func resize(_ start: CGRect, _ h: Handle, _ d: CGVector, ratio: CGFloat? = nil,
            on screen: DisplayGeometry = hd) -> (CGRect, Handle) {
    SelectionMath.resize(start, handle: h, by: d, ratio: ratio, on: screen)
}
expect(resize(box, .right, dv(50, 999)).0, r(100, 100, 250, 100), "edge ignores other axis")
expect(resize(box, .topRight, dv(50, 20)).0, r(100, 100, 250, 120), "corner")
expect(resize(box, .right, dv(10.3, 0)).0, r(100, 100, 210.5, 100), "snaps to pixel")
expect(resize(r(-500, 100, 200, 100), .right, dv(10.3, 0), on: one).0.width, 210, "snaps to 1x pixel")
expect(resize(box, .right, dv(-250, 0)).0, r(50, 100, 50, 100), "flip rect")
expect(resize(box, .right, dv(-250, 0)).1, .left, "flip handle")
expect(resize(box, .topLeft, dv(300, -300)).1, .bottomRight, "corner flips both")
expect(resize(box, .right, dv(-200, 0)).0, r(100, 100, 0.5, 100), "minimum one pixel")
expect(resize(box, .left, dv(200, 0)).0, r(299.5, 100, 0.5, 100), "minimum one pixel left")
expect(resize(box, .right, dv(9999, 0)).0, r(100, 100, 1340, 100), "clamps to display")
expect(resize(r(0, 0, 100, 100), .left, dv(-50, 0)).0, r(0, 0, 100, 100), "already at edge")
expect(resize(r(1439.5, 0, 0.5, 100), .left, dv(0.5, 0)).0.width, 0.5, "minimum at edge stays on display")

// Locked ratio 2:1
expect(resize(box, .topRight, dv(100, 0), ratio: 2).0, r(100, 100, 300, 150), "corner keeps opposite corner")
expect(resize(box, .bottomLeft, dv(0, -50), ratio: 2).0, r(0, 50, 300, 150), "bottom left corner")
expect(resize(box, .right, dv(100, 0), ratio: 2).0, r(100, 75, 300, 150), "edge keeps opposite middle")
expect(resize(box, .top, dv(0, 50), ratio: 2).0, r(50, 100, 300, 150), "top edge")
expect(resize(box, .topRight, dv(9999, 9999), ratio: 2).0, r(100, 100, 1340, 670), "corner hits edge, ratio holds")
expect(resize(box, .right, dv(9999, 0), ratio: 2).0, r(100, 0, 600, 300), "edge limited by centred height")
expect(resize(box, .topRight, dv(-300, -150), ratio: 2).0, r(0, 50, 100, 50), "locked flip")
expect(resize(box, .topRight, dv(-300, -150), ratio: 2).1, .bottomLeft, "locked flip handle")
let tiny = resize(box, .topRight, dv(-200, -100), ratio: 2).0
expect(tiny.size, CGSize(width: 1, height: 0.5), "locked minimum")

// State machine
var state = SelectionState(displays: [hd, one])
expect(state.mode, .idle, "starts idle")
state.press(at: pt(100, 100), display: 0)
state.drag(to: pt(101, 101))
expect(state.rect, nil, "below threshold")
state.drag(to: pt(300.2, 200.2))
expect(state.isDrawingNew, true, "dragging new")
expect(state.rect, r(100, 100, 200, 100), "new rect snapped")
state.release(at: pt(300.2, 200.2), window: r(0, 0, 9, 9))
expect(state.mode, .adjusted, "adjusted")
expect(state.rect, r(100, 100, 200, 100), "drag ignores window")

state.press(at: pt(200, 150), display: 0)
for step in 1...200 { state.drag(to: pt(200 + CGFloat(step) * 0.37, 150)) }
state.drag(to: pt(210, 160))
expect(state.rect, r(110, 110, 200, 100), "move from mouse-down, no drift")
state.release(at: pt(210, 160), window: nil)

state.press(at: pt(310, 160), display: 0)
for step in 1...300 { state.drag(to: pt(310 - CGFloat(step), 160)) }
state.drag(to: pt(310, 160))
expect(state.rect, r(110, 110, 200, 100), "resize back after flip, no drift")
state.release(at: pt(310, 160), window: nil)

state.press(at: pt(900, 500), display: 0)
state.release(at: pt(900, 500), window: nil)
expect(state.rect, r(110, 110, 200, 100), "click on empty keeps selection")

state.nudge(dv(-1, 10))
expect(state.rect, r(109, 120, 200, 100), "nudge")
state.nudge(dv(-500, 0))
expect(state.rect, r(0, 120, 200, 100), "nudge clamps")

state.toggleRatioLock()
expect(state.ratio, 2, "lock")
state.press(at: pt(200, 220), display: 0)
state.drag(to: pt(300, 270))
expect(state.ratio, 2, "lock survives resize")
state.release(at: pt(300, 270), window: nil)
state.press(at: pt(-500, 100), display: 1)
expect(state.ratio, 2, "press alone keeps lock")
state.drag(to: pt(300, 200))
expect(state.ratio, nil, "new selection unlocks")
expect(state.display, 1, "other display")
expect(state.rect, r(-500, 100, 500, 100), "stays on the display it began on")
state.release(at: pt(300, 200), window: nil)

state.press(at: pt(900, 500), display: 0)
state.release(at: pt(900, 500), window: r(800, 400, 200, 200))
expect(state.rect, r(800, 400, 200, 200), "click selects window")
state.select(primary, display: 0)
expect(state.rect, primary, "full display")
state.clear()
expect(state.mode, .idle, "clear")
expect(state.hasSomethingToClear, false, "nothing left")
state.press(at: pt(5, 5), display: 0)
expect(state.hasSomethingToClear, true, "a press counts")

// Pixel under a point matches the crop
func pixel(_ p: CGPoint, _ right: Bool, _ top: Bool) -> String {
    let v = G.pixel(at: p, insideRight: right, insideTop: top, screen: hd, imageWidth: 2880, imageHeight: 1800)!
    return "\(v.x),\(v.y)"
}
let chosen = r(10, 20, 100, 50)
let crop = G.pixelCrop(chosen, screenFrame: primary, imageWidth: 2880, imageHeight: 1800)!
expect(pixel(pt(10, 70), false, true), "\(Int(crop.minX)),\(Int(crop.minY))", "top left pixel")
expect(pixel(pt(110, 20), true, false), "\(Int(crop.maxX) - 1),\(Int(crop.maxY) - 1)", "bottom right pixel")
expect(pixel(pt(1440, 0), false, true), "2879,1799", "clamped at far corner")
expect(pixel(pt(0, 900), false, true), "0,0", "origin")

// Label and toolbar never overlap or leave the display
let label = CGSize(width: 110, height: 24)
func place(_ sel: CGRect) -> (CGRect, CGRect) {
    let tool = CGRect(origin: G.toolbarOrigin(selection: sel, toolbar: bar, container: bounds), size: bar)
    let origin = G.labelOrigin(selection: sel, label: label, obstacles: [tool], container: bounds)
    return (CGRect(origin: origin, size: label), tool)
}
expect(place(r(200, 200, 400, 300)).0.origin, pt(200, 508), "label above")
expect(place(primary).0.origin, pt(8, 868), "label inside for full display")
var bad = 0
for x in stride(from: CGFloat(0), through: 1400, by: 50) {
    for y in stride(from: CGFloat(0), through: 860, by: 20) {
        for w in [CGFloat(1), 40, 120, 500, 1440] {
            for h in [CGFloat(1), 30, 60, 400, 900] {
                let (l, t) = place(r(x, y, min(w, 1440 - x), min(h, 900 - y)))
                if l.intersects(t) || !bounds.contains(l) || !bounds.contains(t) { bad += 1 }
            }
        }
    }
}
expect(bad, 0, "label/toolbar overlap or off screen")

// Magnifier placement
let glass = CGSize(width: 120, height: 124)
expect(G.magnifierOrigin(pointer: pt(500, 500), size: glass, container: bounds), pt(520, 356), "magnifier")
expect(G.magnifierOrigin(pointer: pt(1430, 10), size: glass, container: bounds), pt(1290, 30), "magnifier flips")

// Last region
let region = LastRegion(displayUUID: "A", selection: r(100, 700, 200, 100), screenFrame: primary)
expect(region.rect(in: primary), r(100, 700, 200, 100), "restores")
expect(region.rect(in: left), r(-1820, 780, 200, 100), "relative to the display's top left")
expect(region.rect(in: r(0, 0, 250, 80)), r(50, 0, 200, 80), "clamped to smaller display")
let store = UserDefaults(suiteName: suite)!
let remembered = ScreenshotSettings(defaults: store)
expect(remembered.lastRegion, nil, "no region yet")
remembered.lastRegion = region
expect(remembered.lastRegion, region, "region stored")
store.removePersistentDomain(forName: suite)

// Colour is reported in sRGB
func solid(_ space: CFString, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
    let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: space)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(colorSpace: CGColorSpace(name: space)!, components: [red, green, blue, 1])!)
    c.fill(r(0, 0, 4, 4))
    return c.makeImage()!
}
expect(PixelColor.hex(of: solid(CGColorSpace.sRGB, 1, 0.5019608, 0), x: 1, y: 1), "#FF8000", "sRGB hex")
let p3 = PixelColor.hex(of: solid(CGColorSpace.displayP3, 0.5, 0.25, 0.25), x: 0, y: 0)
expect(p3 != "#804040" && p3 != nil, true, "P3 converted to sRGB (\(p3 ?? "nil"))")

// ---- Marks ----

let red4 = MarkStyle(color: .red, size: 4)
func mark(_ shape: MarkShape, _ id: Int = 1, _ style: MarkStyle = red4) -> Annotation {
    Annotation(id: id, shape: shape, style: style)
}
let sel = r(0, 0, 400, 300)

// Hit testing: stroke only, topmost wins, text by box
let square = mark(.rectangle(r(100, 100, 100, 100)))
expect(AnnotationGeometry.hit(pt(100, 150), square), true, "rect edge")
expect(AnnotationGeometry.hit(pt(107, 150), square), true, "rect within tolerance")
expect(AnnotationGeometry.hit(pt(150, 150), square), false, "rect middle is empty")
let oval = mark(.ellipse(r(100, 100, 100, 60)))
expect(AnnotationGeometry.hit(pt(200, 130), oval), true, "ellipse edge")
expect(AnnotationGeometry.hit(pt(150, 130), oval), false, "ellipse middle")
expect(AnnotationGeometry.hit(pt(102, 102), oval), false, "ellipse box corner")
let line = mark(.line(pt(0, 0), pt(100, 100)))
expect(AnnotationGeometry.hit(pt(50, 55), line), true, "line near")
expect(AnnotationGeometry.hit(pt(50, 80), line), false, "line far")
let words = mark(.text(origin: pt(50, 200), string: "Hello"), 3, MarkStyle(color: .red, size: 20))
expect(AnnotationGeometry.hit(pt(60, 190), words), true, "text box")
expect(AnnotationGeometry.hit(pt(60, 210), words), false, "above text")
expect(AnnotationGeometry.topmost(at: pt(100, 100), in: [square, mark(.line(pt(0, 100), pt(200, 100)), 2)]), 2, "topmost")
expect(AnnotationGeometry.handle(at: pt(201, 199), of: square), .box(.topRight), "corner handle")
expect(AnnotationGeometry.handle(at: pt(100, 100), of: line), .end, "line end handle")
expect(AnnotationGeometry.handles(line).count, 2, "two line handles")

// Move, resize, constraints
expect(AnnotationGeometry.moved(line, by: dv(5, -5)).shape, .line(pt(5, -5), pt(105, 95)), "move line")
expect(AnnotationGeometry.resized(square, handle: .box(.right), by: dv(50, 9), constrain: false).shape,
       .rectangle(r(100, 100, 150, 100)), "resize rect")
expect(AnnotationGeometry.resized(square, handle: .box(.right), by: dv(-150, 0), constrain: false).shape,
       .rectangle(r(50, 100, 50, 100)), "resize flips")
expect(AnnotationGeometry.resized(line, handle: .start, by: dv(10, 0), constrain: false).shape,
       .line(pt(10, 0), pt(100, 100)), "drag line start")
expect(AnnotationGeometry.resized(mark(.freehand([pt(0, 0), pt(5, 10), pt(10, 0)])), handle: .box(.right),
                                  by: dv(10, 0), constrain: false).shape,
       .freehand([pt(0, 0), pt(10, 10), pt(20, 0)]), "scale stroke")
let area = r(0, 0, 200, 100)
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(60, 30), tool: .rectangle, constrain: true, bounds: area),
       pt(60, 60), "square")
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(190, 30), tool: .ellipse, constrain: true, bounds: area),
       pt(100, 100), "circle fits the selection")
expect(AnnotationGeometry.drawingEnd(from: pt(0, 0), to: pt(100, 8), tool: .line, constrain: true, bounds: area),
       pt(100, 0), "horizontal")
let diagonal = AnnotationGeometry.drawingEnd(from: pt(0, 0), to: pt(180, 150), tool: .arrow, constrain: true, bounds: area)
expect([diagonal.x.rounded(), diagonal.y.rounded()], [100, 100], "45 degrees, kept inside")
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(999, -5), tool: .rectangle, constrain: false, bounds: area),
       pt(200, 0), "clamped to selection")

// Arrow head
let head = AnnotationGeometry.arrowHead(from: pt(0, 0), to: pt(100, 0), size: 4)
expect(head[0], pt(100, 0), "tip is the end point")
expect(head[1].x, 80, "head length grows with size")
expect(AnnotationGeometry.arrowHead(from: pt(0, 0), to: pt(10, 0), size: 4)[1].x, 4, "short arrow, short head")

// Gestures and undo/redo
var draw = DrawingState()
func gesture(_ from: CGPoint, _ to: CGPoint, constrain: Bool = false) {
    draw.beginDraw(at: from)
    for i in 1...20 {
        let t = CGFloat(i) / 20
        draw.drag(to: pt(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t), constrain: constrain, bounds: sel)
    }
    draw.endGesture(at: to, constrain: constrain, bounds: sel)
}
draw.choose(.rectangle)
gesture(pt(10, 10), pt(11, 11))
expect(draw.marks.count, 0, "tiny drag leaves nothing")
expect(draw.document.canUndo, false, "and no step")
gesture(pt(10, 10), pt(110, 60))
expect(draw.marks.count, 1, "rectangle drawn")
expect(draw.selectedID, draw.marks[0].id, "new mark selected")
expect(draw.tool, .rectangle, "tool stays")
draw.undo()
expect(draw.marks.count, 0, "one step per gesture")
expect(draw.selectedID, nil, "selection dropped with the mark")
draw.redo()
expect(draw.marks.count, 1, "redo")
let id = draw.marks[0].id
draw.beginMove(id, at: pt(10, 10))
draw.drag(to: pt(30, 30), constrain: false, bounds: sel)
draw.drag(to: pt(10, 10), constrain: false, bounds: sel)
draw.endGesture(at: pt(10, 10), constrain: false, bounds: sel)
draw.undo()
expect(draw.marks.count, 0, "a move that changes nothing adds no step")
draw.redo()
draw.beginMove(id, at: pt(10, 10))
for i in 1...50 { draw.drag(to: pt(10 + CGFloat(i), 10), constrain: false, bounds: sel) }
draw.endGesture(at: pt(60, 10), constrain: false, bounds: sel)
expect(draw.marks[0].shape, .rectangle(r(60, 10, 100, 50)), "moved")
draw.undo()
expect(draw.marks[0].shape, .rectangle(r(10, 10, 100, 50)), "move is one step")
expect(draw.document.canRedo, true, "can redo")
draw.select(draw.marks[0].id)
draw.setColor(.blue)
expect(draw.document.canRedo, false, "new edit clears redo")
expect(draw.marks[0].style.color, .blue, "recoloured")
for v in 5...12 { draw.setSize(CGFloat(v), finished: false) }
draw.setSize(12, finished: true)
draw.undo()
expect(draw.marks[0].style.size, 4, "slider drag is one step")
expect(draw.marks[0].style.color, .blue, "colour step is separate")
expect(draw.sizes[.rectangle], 12, "size remembered per tool")
expect(draw.style(for: .ellipse).size, 4, "other tool unaffected")
draw.select(draw.marks[0].id)
draw.nudge(dv(1, 0), repeating: false)
draw.nudge(dv(1, 0), repeating: true)
draw.nudge(dv(1, 0), repeating: true)
draw.undo()
expect(draw.marks[0].shape, .rectangle(r(10, 10, 100, 50)), "held arrow key is one step")
draw.select(draw.marks[0].id)
draw.deleteSelected()
expect(draw.marks.count, 0, "delete")
draw.undo()
expect(draw.marks.count, 1, "undo delete")
draw.beginDraw(at: pt(5, 5))
draw.drag(to: pt(90, 90), constrain: false, bounds: sel)
expect(draw.visibleMarks.count, 2, "preview while drawing")
draw.abortGesture()
expect(draw.visibleMarks.count, 1, "abort")
draw.choose(.rectangle)
expect(draw.tool, .select, "same tool again returns to selection")

draw.choose(.pencil)
gesture(pt(20, 20), pt(20, 20))
if case .freehand(let points) = draw.marks.last!.shape { expect(points.count, 1, "click makes a dot") }
draw.dropDot(at: pt(20, 20))
expect(draw.marks.count, 1, "double-click removes the dot")
draw.beginDraw(at: pt(0, 0))
for i in 1...100 { draw.drag(to: pt(CGFloat(i) * 0.1, 0), constrain: false, bounds: sel) }
draw.endGesture(at: pt(10.05, 0), constrain: false, bounds: sel)
if case .freehand(let points) = draw.marks.last!.shape {
    expect(points.count < 12, true, "dense points thinned")
    expect([points.first!, points.last!], [pt(0, 0), pt(10.05, 0)], "endpoints exact")
}

let textStyle = MarkStyle(color: .red, size: 20)
let before = draw.marks.count
draw.commitText(id: nil, origin: pt(50, 50), string: "  \n", style: textStyle)
expect(draw.marks.count, before, "blank text not added")
draw.commitText(id: nil, origin: pt(50, 50), string: "hi", style: textStyle)
let textID = draw.marks.last!.id
draw.commitText(id: textID, origin: pt(50, 50), string: "hello", style: textStyle)
draw.undo()
expect(draw.marks.last!.shape, .text(origin: pt(50, 50), string: "hi"), "one step per text edit")
draw.commitText(id: textID, origin: pt(50, 50), string: "", style: textStyle)
expect(draw.marks.count, before, "emptied text removed")
expect(AnnotationRenderer.textSize("a\nb", fontSize: 20).height > AnnotationRenderer.textSize("a", fontSize: 20).height * 1.8,
       true, "two lines")

// Style memory
let memory = UserDefaults(suiteName: suite)!
let styles = ScreenshotSettings(defaults: memory)
expect(styles.markColor, .red, "default colour")
styles.markColor = .pink
styles.markSizes = [.text: 33]
expect(styles.markColor, .pink, "colour stored")
expect(styles.markSizes[.text], 33, "size stored")
memory.removePersistentDomain(forName: suite)

// ---- Rendered export at 1x and 2x ----

/// Gray image of a 200×100 pt display.
func screen(_ scale: Int) -> CGImage {
    let c = CGContext(data: nil, width: 200 * scale, height: 100 * scale, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.5, 0.5, 0.5, 1])!)
    c.fill(r(0, 0, CGFloat(200 * scale), CGFloat(100 * scale)))
    return c.makeImage()!
}

/// Red test at a top-left pixel.
struct Pixels {
    let data: [UInt8]
    let width: Int
    init(_ image: CGImage) {
        width = image.width
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let c = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                          bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: r(0, 0, CGFloat(image.width), CGFloat(image.height)))
        data = bytes
    }
    func isRed(_ x: Int, _ y: Int) -> Bool {
        let i = (y * width + x) * 4
        return data[i] > 170 && data[i + 1] < 90 && data[i + 2] < 90
    }
    func redCount(_ xs: Range<Int>, _ ys: Range<Int>) -> Int {
        ys.reduce(0) { sum, y in sum + xs.filter { isRed($0, y) }.count }
    }
}

for scale in [1, 2] {
    let s = CGFloat(scale)
    let full = screen(scale)
    // Selection (points, bottom-left origin) x 40…160, y 20…80
    let selection = r(40, 20, 120, 60)
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, 200, 100),
                           imageWidth: full.width, imageHeight: full.height)!
    let cropped = full.cropping(to: crop)!
    func export(_ marks: [Annotation]) -> CGImage {
        AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height, scale: s, marks: marks)!
    }
    // A horizontal line at y = 70 pt is 10 pt below the selection's top.
    let lined = export([mark(.line(pt(60, 70), pt(100, 70)))])
    expect([lined.width, lined.height], [120 * scale, 60 * scale], "\(scale)x size unchanged")
    let px = Pixels(lined)
    expect(px.isRed(40 * scale, 10 * scale), true, "\(scale)x line where expected")
    expect(px.isRed(40 * scale, 50 * scale), false, "\(scale)x not mirrored vertically")
    expect(px.isRed(90 * scale, 10 * scale), false, "\(scale)x ends where expected")
    expect(px.isRed(10 * scale, 10 * scale), false, "\(scale)x starts where expected")

    // Outline rect: left edge at x = 50 pt → 10 pt into the crop.
    let boxed = Pixels(export([mark(.rectangle(r(50, 30, 40, 20)))]))
    expect(boxed.isRed(10 * scale, 40 * scale), true, "\(scale)x rect left edge")
    expect(boxed.isRed(30 * scale, 40 * scale), false, "\(scale)x rect middle untouched")

    // Marks outside the selection are clipped away.
    let outside = Pixels(export([mark(.line(pt(0, 5), pt(200, 5)))]))
    expect(outside.redCount(0..<(120 * scale), 0..<(60 * scale)), 0, "\(scale)x clipped")

    // "L" is upright: ink along the bottom and left, none at top right.
    let style = MarkStyle(color: .red, size: 40)
    let size = AnnotationRenderer.textSize("L", fontSize: 40)
    let letter = Pixels(export([mark(.text(origin: pt(60, 75), string: "L"), 1, style)]))
    let left = 20 * scale, top = 5 * scale
    let w = Int(size.width) * scale, h = Int(size.height) * scale
    let columns = (left..<(left + w)).filter { x in letter.redCount(x..<(x + 1), top..<(top + h)) > 0 }
    let rows = (top..<(top + h)).filter { y in letter.redCount(left..<(left + w), y..<(y + 1)) > 0 }
    expect(columns.isEmpty || rows.isEmpty, false, "\(scale)x text drawn inside its box")
    if let x0 = columns.first, let x1 = columns.last, let y0 = rows.first, let y1 = rows.last {
        let midX = (x0 + x1) / 2, midY = (y0 + y1) / 2
        expect(letter.redCount(x0..<midX, y0..<midY) > 0, true, "\(scale)x L has a stem top left")
        expect(letter.redCount((midX + 1)..<(x1 + 1), y0..<midY), 0, "\(scale)x L empty top right")
        expect(letter.redCount((midX + 1)..<(x1 + 1), midY..<(y1 + 1)) > 0, true, "\(scale)x L foot bottom right")
    }
}

// MARK: Phase 4

/// RGB of every pixel, read in the image's own colour space.
struct Raw {
    let width: Int, height: Int
    var data: [UInt8]
    init(_ image: CGImage) {
        width = image.width
        height = image.height
        data = [UInt8](repeating: 0, count: width * height * 4)
        let w = width, h = height
        data.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: FrozenImage.colorSpace(of: image),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
    subscript(x: Int, y: Int) -> [Int] {
        let i = (y * width + x) * 4
        return [Int(data[i]), Int(data[i + 1]), Int(data[i + 2]), Int(data[i + 3])]
    }
}

/// Every pixel different from its neighbours, so any leak is visible.
func noise(_ width: Int, _ height: Int, space name: CFString) -> CGImage {
    var state: UInt32 = 12345
    var data = [UInt8](repeating: 255, count: width * height * 4)
    for i in 0..<data.count where i % 4 != 3 {
        state = state &* 1103515245 &+ 12345
        data[i] = UInt8(truncatingIfNeeded: state >> 16)
    }
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                   space: CGColorSpace(name: name)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: Data(data) as CFData)!, decode: nil,
                   shouldInterpolate: false, intent: .defaultIntent)!
}

expect(FrozenImage.edges(length: 100, block: 10).count, 11, "even blocks")
expect(FrozenImage.edges(length: 101, block: 10).suffix(2), [90, 101], "1 px remainder joins the last block")
expect(FrozenImage.edges(length: 5, block: 10), [0, 5], "image smaller than a block")

/// The block average computed independently of FrozenImage.
func average(_ source: Raw, block: Int, x: Int, y: Int) -> [Int] {
    func span(_ v: Int, _ length: Int) -> Range<Int> {
        let index = min(v / block, max(1, length / block) - 1)
        return index * block..<(index == max(1, length / block) - 1 ? length : (index + 1) * block)
    }
    var sum = [0, 0, 0], n = 0
    for j in span(y, source.height) {
        for i in span(x, source.width) {
            let p = source[i, j]
            for c in 0..<3 { sum[c] += p[c] }
            n += 1
        }
    }
    return [(sum[0] + n / 2) / n, (sum[1] + n / 2) / n, (sum[2] + n / 2) / n, 255]
}

for (scale, space) in [(1, CGColorSpace.sRGB), (2, CGColorSpace.displayP3)] {
    let s = CGFloat(scale)
    let bounds = r(0, 0, 200, 100)
    // Widths that leave a remainder for both block sizes.
    let full = noise(200 * scale + 1, 100 * scale + 1, space: space)
    let width = CGFloat(full.width) / s, height = CGFloat(full.height) / s
    let frozen = FrozenImage(image: full, scale: s)
    let source = Raw(full)
    let selection = r(10, 5, width - 10, 80)
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, width, height),
                           imageWidth: full.width, imageHeight: full.height)!
    let cropped = full.cropping(to: crop)!
    func export(_ marks: [Annotation]) -> Raw {
        Raw(AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height,
                                      scale: s, marks: marks, frozen: frozen)!)
    }
    _ = bounds

    // Fractional rects, one reaching the image's right edge, two overlapping
    // with different block sizes; the later one wins in the overlap.
    let areas: [(CGRect, CGFloat)] = [(r(20.3, 20.6, 60.2, 30.5), 12), (r(70.7, 40.2, 40.1, 25.3), 8),
                                      (r(width - 33.4, 10.5, 33.4, 30), 12)]
    let marks = areas.enumerated().map {
        mark(.pixelate($0.element.0), $0.offset + 1, MarkStyle(color: .red, size: $0.element.1))
    }
    let out = export(marks)
    var wrong = 0, covered = 0, leaked = 0, untouched = 0
    for y in 0..<out.height {
        for x in 0..<out.width {
            let sx = x + Int(crop.minX), sy = y + Int(crop.minY)
            // A pixel is covered when a mark touches any part of it.
            let cell = r(CGFloat(sx) / s, CGFloat(full.height - sy - 1) / s, 1 / s, 1 / s)
            var expected = source[sx, sy]
            var isCovered = false
            for (rect, size) in areas where rect.intersects(cell) {
                expected = average(source, block: Int(size) * scale, x: sx, y: sy)
                isCovered = true
            }
            if isCovered {
                covered += 1
                if out[x, y] == source[sx, sy] { leaked += 1 }
            } else { untouched += 1 }
            if out[x, y] != expected { wrong += 1 }
        }
    }
    expect(wrong, 0, "\(scale)x every pixel is its block average or untouched")
    expect(covered > 1000 && untouched > 1000, true, "\(scale)x both kinds checked")
    expect(leaked, 0, "\(scale)x no original pixel left in a pixelated area")

    // The grid belongs to the image: moving a mark changes no shared pixel.
    let first = export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 12))])
    let shifted = export([mark(.pixelate(r(33.5, 31, 50, 30)), 1, MarkStyle(color: .red, size: 12))])
    let shared = G.pixelCrop(r(34, 32, 40, 20), screenFrame: r(0, 0, width, height),
                             imageWidth: full.width, imageHeight: full.height)!
    var moved = 0
    for y in Int(shared.minY)..<Int(shared.maxY) {
        for x in Int(shared.minX)..<Int(shared.maxX) {
            let ox = x - Int(crop.minX), oy = y - Int(crop.minY)
            if first[ox, oy] != shifted[ox, oy] { moved += 1 }
        }
    }
    expect(moved, 0, "\(scale)x no shimmer when moved")

    // A block size under the minimum is raised to it.
    expect(export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 1))]).data,
           export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 8))]).data,
           "\(scale)x minimum block")

    // Marks draw over pixelation even when drawn first.
    let over = export([mark(.line(pt(20, 45), pt(100, 45))),
                       mark(.pixelate(r(20, 30, 60, 30)), 2, MarkStyle(color: .red, size: 12))])
    let overPixel = over[Int(40 * s) - Int(crop.minX), Int((height - 45) * s) - Int(crop.minY)]
    expect(overPixel[0] > 180 && overPixel[1] < 70, true, "\(scale)x line stays above pixelation (\(overPixel))")

    // Missing source image: no export rather than an unpixelated one.
    expect(AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height, scale: s,
                                     marks: marks) == nil, true, "\(scale)x no export without the source")

}

// Text under pixelation: black on white, at a normal UI size.
for scale in [1, 2] {
    let s = CGFloat(scale)
    func render(_ text: String) -> CGImage {
        let context = CGContext(data: nil, width: 240 * scale, height: 48 * scale, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 240 * scale, height: 48 * scale))
        context.scaleBy(x: s, y: s)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13),
                                                      .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 8, y: 16))
        NSGraphicsContext.current = nil
        return context.makeImage()!
    }
    let image = render("secret 4921 8837")
    let out = Raw(AnnotationRenderer.export(
        cropped: image, crop: r(0, 0, 240 * s, 48 * s), imageHeight: image.height, scale: s,
        marks: [mark(.pixelate(r(0, 0, 240, 48)), 1, MarkStyle(color: .red, size: 12))],
        frozen: FrozenImage(image: image, scale: s))!)
    let before = Raw(image)
    var inkBefore = 0, darkest = 255
    for y in 0..<out.height {
        for x in 0..<out.width {
            if before[x, y][0] < 80 { inkBefore += 1 }
            darkest = min(darkest, out[x, y][0])
        }
    }
    expect(inkBefore > 50, true, "\(scale)x text was there")
    expect(darkest > 100, true, "\(scale)x no glyph-dark pixel survives (darkest \(darkest))")
    if let folder = ProcessInfo.processInfo.environment["MBC_SHOTS"] {
        let url = URL(fileURLWithPath: folder).appendingPathComponent("text\(scale)x.png")
        let result = AnnotationRenderer.export(
            cropped: image, crop: r(0, 0, 240 * s, 48 * s), imageHeight: image.height, scale: s,
            marks: [mark(.pixelate(r(0, 0, 120, 48)), 1, MarkStyle(color: .red, size: 12))],
            frozen: FrozenImage(image: image, scale: s))!
        let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, result, nil)
        _ = CGImageDestinationFinalize(target)
    }
}

// Numbering follows the order of the markers through add, delete, undo, redo.
var steps = DrawingState()
steps.choose(.number)
func place(_ x: CGFloat) {
    steps.beginDraw(at: pt(x, 20))
    steps.endGesture(at: pt(x, 20), constrain: false, bounds: r(0, 0, 200, 100))
}
func order() -> [Int] {
    let numbers = AnnotationGeometry.numbers(steps.visibleMarks)
    return steps.visibleMarks.map { numbers[$0.id]! }
}
place(20); place(60); place(100)
expect(order(), [1, 2, 3], "numbered as added")
let second = steps.marks[1].id, third = steps.marks[2].id
steps.select(second)
steps.deleteSelected()
expect(order(), [1, 2], "no gap after delete")
expect(AnnotationGeometry.numbers(steps.marks)[third], 2, "later marker renumbered")
steps.undo()
expect(AnnotationGeometry.numbers(steps.marks)[third], 3, "undo restores the number")
steps.redo()
expect(order(), [1, 2], "redo")
steps.undo(); steps.undo()
expect(order(), [1, 2], "undo an add")
place(140)
expect(order(), [1, 2, 3], "add after undo")
steps.beginDraw(at: pt(20, 50))
steps.drag(to: pt(500, 70), constrain: false, bounds: r(0, 0, 200, 100))
expect(order(), [1, 2, 3, 4], "marker being placed already numbered")
steps.endGesture(at: pt(80, 70), constrain: false, bounds: r(0, 0, 200, 100))
expect(steps.marks.last!.shape, .number(pt(80, 70)), "drag positions the marker")
expect(AnnotationGeometry.handles(steps.marks.last!).count, 0, "no resize handles")
steps.setSize(40, finished: true)
expect(AnnotationGeometry.frame(steps.selected!).width, 40, "size control is the diameter")

expect(AnnotationRenderer.digitColor(on: .white).components![0], 0, "black on white")
expect(AnnotationRenderer.digitColor(on: .red).components![0], 1, "white on red")
expect(AnnotationRenderer.digitColor(on: .gold).components![0], 0, "black on gold")
expect(AnnotationRenderer.digitColor(on: .black).components![0], 1, "white on black")

// Hit testing follows what is on top, not the order of drawing.
let note = mark(.line(pt(20, 40), pt(100, 40)), 1)
let blur = mark(.pixelate(r(20, 20, 80, 40)), 2, MarkStyle(color: .red, size: 12))
let glow = mark(.highlight(r(40, 30, 40, 20)), 3, MarkStyle(color: .red, size: 1))
let layered = [note, glow, blur]
expect(AnnotationGeometry.topmost(at: pt(60, 40), in: layered), 1, "line above highlight and pixelation")
expect(AnnotationGeometry.topmost(at: pt(60, 30), in: layered), 3, "highlight above pixelation")
expect(AnnotationGeometry.topmost(at: pt(60, 23), in: layered), 2, "pixelation hit anywhere")
expect(AnnotationGeometry.topmost(at: pt(60, 40), in: [glow]), 3, "highlight hit anywhere inside")

// Tiny areas, flattening resizes, style targets.
var thin = DrawingState()
for tool in [MarkTool.pixelate] {
    thin.choose(tool)
    thin.beginDraw(at: pt(10, 10))
    thin.endGesture(at: pt(60, 11), constrain: false, bounds: r(0, 0, 200, 100))
    expect(thin.marks.count, 0, "\(tool) thin drag ignored")
    thin.beginDraw(at: pt(10, 10))
    thin.endGesture(at: pt(60, 40), constrain: true, bounds: r(0, 0, 200, 100))
    expect(AnnotationGeometry.frame(thin.marks[0]), r(10, 10, 50, 50), "\(tool) Shift draws a square")
    thin.beginResize(.box(Handle(dx: 1, dy: 0)), at: pt(60, 35))
    thin.endGesture(at: pt(10, 35), constrain: false, bounds: r(0, 0, 200, 100))
    expect(AnnotationGeometry.frame(thin.marks[0]).width, 50, "\(tool) flattening resize reverted")
    expect(thin.styleTarget?.tool, MarkTool.pixelate, "\(tool) popover")
    thin.deleteSelected()
    thin.choose(.select)
}

// The highlight marker: what counts as a drag, Shift, handles and colour.
do {
    let area = r(0, 0, 200, 100)
    var pen = DrawingState()
    pen.choose(.highlight)
    for (end, kept) in [(pt(60, 11.5), false), (pt(12, 30), false), (pt(60, 12), true), (pt(13, 13), true)] {
        pen.beginDraw(at: pt(10, 10))
        pen.endGesture(at: end, constrain: false, bounds: area)
        expect(pen.marks.count, kept ? 1 : 0, "highlight drag to \(end)")
        if kept { pen.undo() }
    }
    pen.beginDraw(at: pt(10, 10))
    pen.endGesture(at: pt(60, 40), constrain: true, bounds: area)
    expect(AnnotationGeometry.frame(pen.marks[0]), r(10, 10, 50, 30), "Shift without an earlier highlight is free")
    pen.beginDraw(at: pt(80, 50))
    pen.endGesture(at: pt(150, 51), constrain: true, bounds: area)
    expect(AnnotationGeometry.frame(pen.marks[1]), r(80, 50, 70, 30), "Shift keeps the earlier height")
    pen.beginDraw(at: pt(80, 50))
    pen.endGesture(at: pt(150, 40), constrain: true, bounds: area)
    expect(AnnotationGeometry.frame(pen.marks[2]), r(80, 20, 70, 30), "Shift follows the drag downwards")
    expect([pen.styleTarget?.style.color], [MarkColor.markerYellow], "yellow by default, with a popover")
    pen.setColor(.markerPink)
    expect([pen.marks[2].style.color, pen.markerColor, pen.color, pen.coverColor],
           [.markerPink, .markerPink, .red, .black], "marker colour is its own")
    pen.undo()
    expect(pen.marks[2].style.color, .markerYellow, "recolour undone")
    pen.redo()
    expect(pen.marks[2].style.color, .markerPink, "and redone")
    pen.beginMove(pen.marks[2].id, at: pt(100, 30))
    pen.endGesture(at: pt(105, 35), constrain: false, bounds: area)
    expect(AnnotationGeometry.frame(pen.marks[2]), r(85, 25, 70, 30), "moved")
    pen.deleteSelected()
    expect(pen.marks.count, 2, "deleted")
    let strip = mark(.highlight(r(20, 20, 60, 3)), 1, MarkStyle(color: .markerYellow, size: 1))
    expect(AnnotationGeometry.handles(strip).count, 6, "thin strip has no top and bottom middle handles")
    expect(AnnotationGeometry.handle(at: pt(50, 21.5), of: strip) == nil, true, "its middle can be taken hold of")
    expect(AnnotationGeometry.topmost(at: pt(50, 24), in: [strip]), 1, "with a little room around it")
    expect(AnnotationGeometry.topmost(at: pt(50, 40), in: [strip]), nil, "but not far off")
    expect(MarkColor.markers.count == 6 && MarkColor.pens.count == 8, true, "two palettes")
}

// Exported pixels of the marker, and the contrast of text under it.
func rgb(_ color: CGColor) -> [Int] { color.components!.prefix(3).map { Int(($0 * 255).rounded()) } }
func luminance(_ p: [Int]) -> Double {
    let c = p.prefix(3).map { v -> Double in
        let x = Double(v) / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}
func contrast(_ a: [Int], _ b: [Int]) -> Double {
    let x = luminance(a), y = luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
/// A 200 × 80 pt page: `paper`, with 10 pt columns of each ink from x = 20.
func page(_ paper: [Int], _ inks: [[Int]], scale: Int, alpha: CGFloat = 1) -> CGImage {
    let context = CGContext(data: nil, width: 200 * scale, height: 80 * scale, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    func fill(_ c: [Int], _ rect: CGRect) {
        context.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     components: c.map { CGFloat($0) / 255 } + [alpha])!)
        context.fill(rect)
    }
    fill(paper, r(0, 0, 200, 80))
    for (i, ink) in inks.enumerated() {
        context.clear(r(20 + CGFloat(i) * 12, 10, 6, 60))
        fill(ink, r(20 + CGFloat(i) * 12, 10, 6, 60))
    }
    return context.makeImage()!
}
func marked(_ image: CGImage, _ marks: [Annotation], scale: Int) -> Raw {
    Raw(AnnotationRenderer.export(cropped: image, crop: r(0, 0, CGFloat(image.width), CGFloat(image.height)),
                                  imageHeight: image.height, scale: CGFloat(scale), marks: marks,
                                  frozen: FrozenImage(image: image, scale: CGFloat(scale)))!)
}
func glowing(_ rect: CGRect, _ color: MarkColor, _ id: Int = 1) -> Annotation {
    mark(.highlight(rect), id, MarkStyle(color: color, size: 1))
}
func near<A: BinaryInteger, B: BinaryInteger>(_ a: [A], _ b: [B]) -> Bool { (0..<3).allSatisfy { abs(Int(a[$0]) - Int(b[$0])) <= 1 } }

var lowestBlack = 99.0, lowestWhite = 99.0
var lowest: [String: Double] = [:]
for scale in [1, 2] {
    let s = CGFloat(scale)
    let inks = [[0, 0, 0], [110, 110, 115], [200, 0, 14], [30, 80, 200], [255, 255, 255]]
    let papers: [(String, [Int], [[Int]])] = [
        ("white", [255, 255, 255], inks), ("off-white", [240, 240, 240], inks),
        ("black", [0, 0, 0], [[255, 255, 255], [170, 170, 170], [255, 105, 97], [120, 170, 255], [0, 0, 0]]),
        ("dark", [30, 30, 30], [[255, 255, 255], [170, 170, 170], [255, 105, 97], [120, 170, 255], [0, 0, 0]]),
        ("dark grey", [51, 51, 51], [[255, 255, 255], [170, 170, 170], [255, 105, 97], [120, 170, 255], [0, 0, 0]])
    ]
    let band = r(10.3, 20.6, 100.2, 30.5)
    for (name, paper, inks) in papers {
        let image = page(paper, inks, scale: scale), before = marked(image, [], scale: scale)
        let darkPage = paper[0] < 100
        for color in MarkColor.markers {
            let out = marked(image, [glowing(band, color)], scale: scale)
            let tone = rgb(darkPage ? color.darkTone : color.cgColor)
            let pixels = FrozenImage(image: image, scale: s).pixelRect(band)
            var wrong = 0, outside = 0
            for y in 0..<out.height {
                for x in 0..<out.width {
                    if pixels.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) {
                        let was = before[x, y].map { Int($0) }
                        let want = (0..<3).map { darkPage ? max(was[$0], tone[$0]) : (was[$0] * tone[$0] + 127) / 255 }
                        if !near(out[x, y], want) || out[x, y][3] != 255 { wrong += 1 }
                    } else if out[x, y] != before[x, y] { outside += 1 }
                }
            }
            expect(wrong, 0, "\(scale)x \(color) on \(name): every pixel inside tinted")
            expect(outside, 0, "\(scale)x \(color) on \(name): nothing outside changes")
            // Contrast of each ink against the paper, from the exported pixels.
            let y = out.height - Int(35 * s)
            let ground = out[Int(14 * s), y].map { Int($0) }
            for (i, ink) in inks.enumerated() where ink != paper {
                let seen = out[Int((23 + CGFloat(i) * 12) * s), y].map { Int($0) }
                let after = contrast(seen, ground), key = "\(ink) on \(name)"
                lowest[key] = min(lowest[key] ?? 99, after)
                if ink == [0, 0, 0] && !darkPage { lowestBlack = min(lowestBlack, after) }
                if ink == [255, 255, 255] && darkPage { lowestWhite = min(lowestWhite, after) }
            }
        }
    }

    // Overlaps: the same colour never darkens, another colour replaces.
    let white = page([255, 255, 255], [], scale: scale)
    let first = glowing(r(10, 20, 60, 30), .markerYellow), second = glowing(r(40, 30, 60, 30), .markerYellow, 2)
    let both = marked(white, [first, second], scale: scale)
    let overlap = both[Int(55 * s), both.height - Int(40 * s)]
    expect(near(overlap, rgb(MarkColor.markerYellow.cgColor)), true, "\(scale)x overlap no darker (\(overlap))")
    let mixed = marked(white, [first, glowing(r(40, 30, 60, 30), .markerBlue, 2)], scale: scale)
    expect(near(mixed[Int(55 * s), mixed.height - Int(40 * s)], rgb(MarkColor.markerBlue.cgColor)), true,
           "\(scale)x the later colour wins")

    // A thin strip on whole image pixels, from a fractional position.
    let strip = marked(white, [glowing(r(10.4, 20.3, 50.2, 3), .markerPink)], scale: scale)
    let rows = (0..<strip.height).filter { strip[Int(30 * s), $0][1] != 255 }
    expect(rows.count, scale == 1 ? 4 : 7, "\(scale)x thin strip rows")
    expect(Set(rows.map { strip[Int(30 * s), $0] }).count, 1, "\(scale)x its edges are not blended")

    // Clear and half-clear pixels keep their alpha.
    for alpha in [CGFloat(0), 0.5] {
        let glass = page([255, 255, 255], [], scale: scale, alpha: alpha)
        let before = marked(glass, [], scale: scale), after = marked(glass, [glowing(r(10, 20, 60, 30), .markerGreen)], scale: scale)
        var changed = 0
        for y in 0..<after.height { for x in 0..<after.width where after[x, y][3] != before[x, y][3] { changed += 1 } }
        expect(changed, 0, "\(scale)x alpha \(alpha) unchanged")
    }

    // Mostly dark content gets the dark blend; its light part is left alone.
    let split = page([30, 30, 30], [[255, 255, 255]], scale: scale)
    let across = marked(split, [glowing(r(10, 20, 100, 30), .markerYellow)], scale: scale)
    expect(near(across[Int(23 * s), across.height - Int(35 * s)], [255, 255, 255]), true, "\(scale)x light ink on dark stays white")

    // Pixelated under it, covers and other marks over it.
    let text = page([255, 255, 255], [[0, 0, 0], [0, 0, 0], [0, 0, 0]], scale: scale)
    let blur = mark(.pixelate(r(10, 10, 60, 60)), 2, MarkStyle(color: .red, size: 12))
    let hidden = marked(text, [blur], scale: scale)
    let tinted = marked(text, [glowing(r(10, 20, 60, 30), .markerYellow), blur], scale: scale)
    let tone = rgb(MarkColor.markerYellow.cgColor)
    var unlike = 0
    for y in (tinted.height - Int(50 * s))..<(tinted.height - Int(20 * s)) {
        for x in Int(10 * s)..<Int(70 * s) {
            let was = hidden[x, y].map { Int($0) }
            if !near(tinted[x, y], (0..<3).map { (was[$0] * tone[$0] + 127) / 255 }) { unlike += 1 }
        }
    }
    expect(unlike, 0, "\(scale)x the tint is of the pixelated blocks, not the original")
    let covered = marked(text, [mark(.cover(r(20, 30, 20, 20)), 2, MarkStyle(color: .black, size: 1)),
                                mark(.line(pt(20, 25), pt(60, 25)), 3, MarkStyle(color: .red, size: 4)),
                                glowing(r(10, 20, 60, 40), .markerYellow)], scale: scale)
    expect(covered[Int(30 * s), covered.height - Int(40 * s)], [22, 22, 22, 255], "\(scale)x cover above the highlight")
    expect(near(covered[Int(50 * s), covered.height - Int(25 * s)], rgb(MarkColor.red.cgColor)), true,
           "\(scale)x a line keeps its colour")

    // The screen draws the marks in a layer above the image: the same pixels.
    let image = page([30, 30, 30], [[255, 255, 255], [170, 170, 170]], scale: scale)
    let marks = [glowing(r(10.3, 20.6, 80, 30), .markerBlue)]
    func context() -> CGContext {
        CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let layer = context()
    layer.scaleBy(x: s, y: s)
    AnnotationRenderer.draw(marks, in: layer, area: r(0, 0, 200, 80), frozen: FrozenImage(image: image, scale: s))
    let screen = context(), whole = r(0, 0, CGFloat(image.width), CGFloat(image.height))
    screen.draw(image, in: whole)
    screen.draw(layer.makeImage()!, in: whole)
    expect(Raw(screen.makeImage()!).data, marked(image, marks, scale: scale).data, "\(scale)x screen equals export")
}
for (key, value) in lowest.sorted(by: { $0.key < $1.key }) { print("contrast under marker, lowest colour: \(key) \(String(format: "%.2f", value))") }
print(String(format: "lowest black on light %.2f, white on dark %.2f", lowestBlack, lowestWhite))
expect(lowestBlack >= 4.5 && lowestWhite >= 4.5, true, "text stays readable")

expect(DrawingState(sizes: [.pixelate: 2]).style(for: .pixelate).size, 8, "stored size clamped")
expect(DrawingState().style(for: .pixelate).size, 12, "default block")

// MARK: Phase 5

let nameDate = Date(timeIntervalSince1970: 1_798_476_181) // 2026-12-28 16:43:01 UTC
let utc = TimeZone(identifier: "UTC")!
expect(FileNameRule.baseName(for: nameDate, timeZone: utc), "Screenshot_2026-12-28_16-43-01", "default name")
expect(FileNameRule.cleaned("../../.hidden/a:b*c?d\"e<f>g|h%i\\j\n"), "hiddenabcdefghij",
       "unsafe characters and leading dots")
expect(FileNameRule.cleaned("  . .x "), "x", "leading dots and spaces")
expect(FileNameRule.cleaned("{nope} 截图"), "{nope} 截图", "braces and other scripts kept")
expect(FileNameRule.cleaned(String(repeating: "长", count: 300)).utf8.count <= FileNameRule.maximumBytes,
       true, "length limited")

let oldSuite = "mbc-tests-\(ProcessInfo.processInfo.processIdentifier)"
let oldDefaults = UserDefaults(suiteName: oldSuite)!
oldDefaults.set("jpg", forKey: "screenshot.format")
let fresh = ScreenshotSettings(defaults: oldDefaults)
expect([fresh.margin, fresh.windowShadow, fresh.transparentBackground, fresh.notifies, fresh.playsSound, fresh.haptics],
       [false, true, true, true, true, true], "finishing defaults with older settings")
expect(fresh.finishOptions.transparent, false, "jpg is never transparent")
fresh.format = .png
expect(fresh.finishOptions.transparent, true, "png follows the setting")
fresh.transparentBackground = false
expect(fresh.finishOptions.transparent, false, "setting off")
oldDefaults.removePersistentDomain(forName: oldSuite)

expect(WindowPicking.info(at: pt(5, 5), in: [WindowInfo(frame: r(0, 0, 50, 50), layer: 0, alpha: 1, id: 7)])?.id, 7,
       "picked window keeps its id")

/// A window-like image: noisy content, clear rounded corners, and translucent
/// stripes whose alpha differs from the background's (as text in a vibrant window).
func windowImage(_ w: Int, _ h: Int, radius: CGFloat) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: radius,
                     cornerHeight: radius, transform: nil))
    c.clip()
    c.draw(noise(w, h, space: CGColorSpace.sRGB), in: CGRect(x: 0, y: 0, width: w, height: h))
    c.setBlendMode(.destinationIn)
    for x in stride(from: 0, to: w, by: 2) {
        c.setFillColor(CGColor(gray: 0, alpha: x % 4 == 0 ? 0.6 : 0.9))
        c.fill(CGRect(x: x, y: 0, width: 2, height: h))
    }
    return c.makeImage()!
}

for scale in [1, 2] {
    let s = CGFloat(scale)
    let displayW = 300 * scale, displayH = 200 * scale
    let front = windowImage(100 * scale, 80 * scale, radius: 12 * s)
    let back = solid(CGColorSpace.sRGB, 0, 0, 1)
    let frontPixels = r(40 * s, 30 * s, 100 * s, 80 * s), backPixels = r(100 * s, 90 * s, 120 * s, 70 * s)
    let composite = Finishing.composite([(front, frontPixels), (back, backPixels)], width: displayW,
                                        height: displayH, space: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let raw = Raw(composite)
    expect(raw[Int(10 * s), Int(10 * s)][3], 0, "\(scale)x outside the windows is clear")
    expect(raw[Int(40 * s), Int(30 * s)][3], 0, "\(scale)x corner is clear")
    expect(raw[Int(200 * s), Int(150 * s)], [0, 0, 255, 255], "\(scale)x back window placed from the top left")
    expect(raw[Int(120 * s), Int(100 * s)] == [0, 0, 255, 255], false, "\(scale)x front window is on top")

    // Pixelate the whole front window, then run the real export and finishing.
    let base = FrozenImage(image: composite, scale: s, shapes: [frontPixels, backPixels])
    let selection = r(40, 40, 180, 130) // points, bottom-left origin
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, 300, 200), imageWidth: displayW, imageHeight: displayH)!
    let cropped = composite.cropping(to: crop)!
    let cover = mark(.pixelate(r(40, 90, 100, 80)), 1, MarkStyle(color: .red, size: 12))
    let marked = AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: displayH, scale: s,
                                           marks: [cover], frozen: base)!
    let out = Raw(marked)
    var originals = Set<[Int]>()
    for y in Int(30 * s)..<Int(110 * s) {
        for x in Int(40 * s)..<Int(140 * s) where raw[x, y][3] > 0 { originals.insert(raw[x, y]) }
    }
    var leaked = 0, soft = 0
    for y in 0..<Int(80 * s) {
        for x in 0..<Int(100 * s) {
            let p = out[x, y]
            if originals.contains(p) { leaked += 1 }
            // Away from the rounded corners everything is fully opaque.
            let corner = min(CGFloat(x), 100 * s - CGFloat(x)) < 32 * s && min(CGFloat(y), 80 * s - CGFloat(y)) < 32 * s
            if !corner && p[3] != 255 { soft += 1 }
        }
    }
    expect(leaked, 0, "\(scale)x no original window pixel in the pixelated area")
    expect(soft, 0, "\(scale)x translucent content cannot show through alpha")
    // A block is one value: the alpha stripes are gone.
    let b = 12 * scale, bx = (Int(40 * s) / b + 3) * b - Int(crop.minX), by = (Int(30 * s) / b + 3) * b - Int(crop.minY)
    expect((0..<b).allSatisfy { dx in (0..<b).allSatisfy { dy in out[bx + dx, by + dy] == out[bx, by] } }, true,
           "\(scale)x block is uniform")

    // The same with opaque content, where an untouched pixel would match, and a
    // control proving the check can fail.
    let opaque = noise(100 * scale, 80 * scale, space: CGColorSpace.sRGB)
    let whole = Finishing.composite([(opaque, frontPixels)], width: displayW, height: displayH,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let wholeRaw = Raw(whole)
    var secret = Set<[Int]>()
    for y in Int(30 * s)..<Int(110 * s) { for x in Int(40 * s)..<Int(140 * s) { secret.insert(wholeRaw[x, y]) } }
    let windowArea = r(40, 90, 100, 80)
    let windowCrop = G.pixelCrop(windowArea, screenFrame: r(0, 0, 300, 200), imageWidth: displayW,
                                 imageHeight: displayH)!
    let part = whole.cropping(to: windowCrop)!
    func finished(_ marks: [Annotation], transparent: Bool) -> Int {
        let base = FrozenImage(image: whole, scale: s, shapes: [frontPixels])
        let content = marks.isEmpty ? part : AnnotationRenderer.export(
            cropped: part, crop: windowCrop, imageHeight: displayH, scale: s, marks: marks, frozen: base)!
        let f = Raw(Finishing.compose(content, shape: part, scale: s, shadow: .window, transparent: transparent)!)
        var count = 0
        for y in 0..<f.height { for x in 0..<f.width where secret.contains(f[x, y]) && f[x, y][0] != f[x, y][1] { count += 1 } }
        return count
    }
    let hide = [mark(.pixelate(windowArea), 1, MarkStyle(color: .red, size: 12))]
    for transparent in [true, false] {
        expect(finished(hide, transparent: transparent), 0, "\(scale)x opaque window: nothing original survives")
        expect(finished([], transparent: transparent) > 1000, true, "\(scale)x control: the check sees originals")
    }

    for transparent in [true, false] {
        for style in [ShadowStyle.window, .margin] {
            let final = Finishing.compose(marked, shape: cropped, scale: s, shadow: style, transparent: transparent)!
            let f = Raw(final)
            let left = Int(style.side) * scale, top = Int(style.top) * scale
            expect([final.width, final.height],
                   [marked.width + 2 * left, marked.height + Int(style.top + style.bottom) * scale],
                   "\(scale)x canvas grows for the shadow")
            var found = 0, shifted = 0
            for y in 0..<f.height {
                for x in 0..<f.width where originals.contains(f[x, y]) && f[x, y][0] != f[x, y][1] { found += 1 }
            }
            for y in 4..<Int(70 * s) {
                for x in Int(34 * s)..<Int(60 * s) where f[x + left, y + top] != out[x, y] { shifted += 1 }
            }
            expect(found, 0, "\(scale)x no original pixel anywhere after finishing")
            expect(shifted, 0, "\(scale)x content and marks stay aligned")
            let edge = f[0, f.height / 2]
            expect(edge[3] < 8 || !transparent, true, "\(scale)x shadow fades out before the edge (\(edge))")
            if transparent {
                let below = f[left + Int(50 * s), top + Int(80 * s) + Int(4 * s)]
                expect(below[3] > 10 && below[0] == 0 && below[2] == 0, true, "\(scale)x black shadow under the window (\(below))")
            } else {
                var clear = 0
                for y in 0..<f.height { for x in 0..<f.width where f[x, y][3] != 255 { clear += 1 } }
                expect(clear, 0, "\(scale)x opaque output")
                expect(edge, [255, 255, 255, 255], "\(scale)x white background")
                let below = f[left + Int(50 * s), top + Int(80 * s) + Int(4 * s)]
                expect(below[0] < 250 && below[0] == below[2], true, "\(scale)x grey shadow on white (\(below))")
            }
        }
    }

    // Gaps between windows: clear when transparent, white otherwise, even
    // under a highlight.
    let lit = AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: displayH, scale: s,
                                        marks: [mark(.highlight(r(60, 100, 30, 30)))], frozen: base)!
    let gapX = Int(150 * s) - Int(crop.minX), gapY = Int(40 * s) - Int(crop.minY)
    expect(Raw(lit)[gapX, gapY][3], 0, "\(scale)x a highlight leaves clear areas clear")
    let flat = Raw(Finishing.compose(lit, shape: cropped, scale: s, shadow: nil, transparent: false)!)
    expect(flat[gapX, gapY], [255, 255, 255, 255], "\(scale)x gap is white without transparency")
}

// MARK: Phase 6

typealias P = PinGeometry
expect(P.zoom(1, by: 100), 4, "zoom upper limit")
expect(P.zoom(1, by: 0.001), 0.25, "zoom lower limit")
expect(P.zoom(0.9, by: 1.3), 1, "sticks at 100% going up")
expect(P.zoom(1.2, by: 0.5), 1, "sticks at 100% going down")
expect(P.zoom(1, by: 1.5), 1.5, "leaves 100%")
let zoomed = P.frame(r(100, 100, 200, 100), base: CGSize(width: 200, height: 100), zoom: 2,
                     anchor: CGPoint(x: 150, y: 175))
expect(zoomed, r(50, 25, 400, 200), "zoom keeps the point under the pointer and the ratio")
let screens = [r(0, 0, 1440, 900), r(1440, 0, 1920, 1080)]
expect(P.reachable(r(100, 100, 200, 100), screens: screens), r(100, 100, 200, 100), "on screen stays")
expect(P.reachable(r(-190, 100, 200, 100), screens: screens), r(-152, 100, 200, 100), "pulled back from the left")
expect(P.reachable(r(100, 2000, 200, 100), screens: screens).minY <= 1080 - 48, true, "pulled back from above")
let orphan = P.reachable(r(2000, 500, 300, 200), screens: [r(0, 0, 1440, 900)])
expect(orphan, r(1392, 500, 300, 200), "after its display goes away")
expect(P.reachable(r(5, 5, 10, 10), screens: screens), r(5, 5, 10, 10), "tiny pin")

// Toolbar, popover, pin button and size label: on the display, never overlapping.
var clashes = 0, inside = 0, placements = 0
for bounds in [r(0, 0, 1440, 900), r(0, 0, 1512, 950), r(0, 0, 3440, 1440), r(0, 0, 1024, 640)] {
    let xs: [CGFloat] = [0, 3, 40, bounds.width / 2 - 100, bounds.width - 300, bounds.width - 60, bounds.width - 6]
    let ys: [CGFloat] = [0, 3, 30, 60, bounds.height / 2, bounds.height - 90, bounds.height - 40, bounds.height - 6]
    for x in xs {
        for y in ys {
            for size in [CGSize(width: 6, height: 6), CGSize(width: 250, height: 40), CGSize(width: 600, height: 300),
                         CGSize(width: bounds.width, height: bounds.height)] {
                let selection = r(x, y, size.width, size.height).intersection(bounds)
                if selection.isEmpty { continue }
                let barSize = CGSize(width: 582, height: 40)
                let bar = CGRect(origin: G.toolbarOrigin(selection: selection, toolbar: barSize, container: bounds),
                                 size: barSize)
                for anchor in [bar.minX + 27, bar.midX, bar.maxX - 250] {
                    let popoverSize = CGSize(width: 250, height: 52)
                    let popover = CGRect(origin: G.popoverOrigin(toolbar: bar, popover: popoverSize, anchorX: anchor,
                                                                 selection: selection, container: bounds),
                                         size: popoverSize)
                    let pin = CGRect(origin: G.pinOrigin(selection: selection, button: CGSize(width: 34, height: 34),
                                                         obstacles: [bar, popover], container: bounds),
                                     size: CGSize(width: 34, height: 34))
                    let labelSize = CGSize(width: 130, height: 24)
                    let label = CGRect(origin: G.labelOrigin(selection: selection, label: labelSize,
                                                             obstacles: [bar, popover, pin], container: bounds),
                                       size: labelSize)
                    let controls = [bar, popover, pin, label]
                    placements += 1
                    if controls.contains(where: { !bounds.contains($0) }) { inside += 1 }
                    for i in 0..<4 { for j in (i + 1)..<4 where controls[i].intersects(controls[j]) { clashes += 1 } }
                }
            }
        }
    }
}
expect(placements > 2000, true, "many placements (\(placements))")
expect(inside, 0, "every control stays on the display")
expect(clashes, 0, "no two controls overlap")
expect(G.pinOrigin(selection: r(200, 200, 300, 200), button: CGSize(width: 34, height: 34), obstacles: [],
                   container: r(0, 0, 1440, 900)), CGPoint(x: 508, y: 366), "pin outside the top right")
expect(G.pinOrigin(selection: r(0, 0, 1440, 900), button: CGSize(width: 34, height: 34), obstacles: [],
                   container: r(0, 0, 1440, 900)), CGPoint(x: 1398, y: 858), "pin inside for the full display")

// Line order and Chinese spacing.
func piece(_ t: String, _ x: CGFloat, _ y: CGFloat) -> TextPiece { TextPiece(string: t, box: r(x, y, 50, 20)) }
expect(TextLayout.text([piece("world", 80, 101), piece("second", 10, 70), piece("Hello", 10, 100)]),
       "Hello world\nsecond", "reading order")
expect(TextLayout.text([piece("中文", 10, 100), piece("识别", 80, 100)]), "中文识别", "no space between Chinese pieces")
expect(TextLayout.text([piece("版本", 10, 100), piece("2.0", 80, 100)]), "版本 2.0", "space before Latin text")
expect(TextLayout.text([piece("a", 10, 100), piece("b", 10, 20)]), "a\n\nb", "paragraph gap")
expect(TextLayout.tightened("你 好 ， 世 界 hello world 好"), "你好，世界 hello world 好", "spaces inside Chinese")

/// Black text on white at a normal on-screen size, 2 px per point.
func textImage(_ lines: [String]) -> CGImage {
    let width = 420, height = 30 * lines.count + 30
    let c = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: 2, y: 2)
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    for (i, line) in lines.enumerated() {
        NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 16),
                                                      .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 16, y: height - 34 - i * 30))
    }
    NSGraphicsContext.current = nil
    return c.makeImage()!
}
func read(_ image: CGImage) -> String {
    (try? TextRecognizer.text(in: image, using: TextRecognizer.request())) ?? "<failed>"
}
let languages = (try? TextRecognizer.request().recognitionLanguages) ?? []
expect(languages, ["zh-Hans", "zh-Hant", "en-US"], "languages supported here")
let english = read(textImage(["The quick brown fox jumps over the lazy dog.", "Invoice number 4921, due Friday."]))
expect(english, "The quick brown fox jumps over the lazy dog.\nInvoice number 4921, due Friday.", "English")
let chinese = read(textImage(["今天天气很好，我们去公园散步。", "会议时间改到下午三点。"]))
expect(chinese.filter { !$0.isPunctuation }, "今天天气很好我们去公园散步\n会议时间改到下午三点", "Simplified Chinese (\(chinese))")
let mixed = read(textImage(["请打开 Settings 页面", "版本 2.5 已经发布"]))
expect(mixed.replacingOccurrences(of: " ", with: ""), "请打开Settings页面\n版本2.5已经发布", "mixed (\(mixed))")
expect(read(textImage([])), "", "nothing to find")

// Pixelated text is not returned; the rest is.
do {
    let image = textImage(["password hunter2 secret", "public notice board"])
    let h = CGFloat(image.height) / 2
    let hidden = AnnotationRenderer.export(
        cropped: image, crop: r(0, 0, CGFloat(image.width), CGFloat(image.height)), imageHeight: image.height,
        scale: 2, marks: [mark(.pixelate(r(0, h - 40, 420, 32)), 1, MarkStyle(color: .red, size: 12))],
        frozen: FrozenImage(image: image, scale: 2))!
    let got = read(hidden).lowercased()
    expect(read(image).lowercased().contains("hunter2"), true, "control: readable before")
    expect(["password", "hunter", "secret"].contains { got.contains($0) }, false, "pixelated text not returned (\(got))")
    expect(got.contains("public notice board"), true, "other text still read")
}

// Clean-up removes only our own old files.
do {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("mbc-clean-\(UUID().uuidString)")
    let folder = root.appendingPathComponent("preview")
    let old = Date(timeIntervalSinceNow: -2 * 24 * 3600)
    func age(_ url: URL) { try! files.setAttributes([.modificationDate: old], ofItemAtPath: url.path) }
    func there(_ url: URL) -> Bool { (try? files.attributesOfItem(atPath: url.path)) != nil }
    let mine = try! PreviewFiles.write(Data([1]), baseName: "a", ext: "png", in: folder)
    let again = try! PreviewFiles.write(Data([2]), baseName: "a", ext: "png", in: folder)
    let fresh = try! PreviewFiles.write(Data([3]), baseName: "b", ext: "png", in: folder)
    expect([mine.lastPathComponent, again.lastPathComponent], ["a.png", "a-2.png"], "never overwrites")
    let foreign = folder.appendingPathComponent("foreign.png")
    try! Data([4]).write(to: foreign)
    let sub = folder.appendingPathComponent("sub")
    try! files.createDirectory(at: sub, withIntermediateDirectories: false)
    let outside = try! PreviewFiles.write(Data([5]), baseName: "outside", ext: "png", in: root.appendingPathComponent("other"))
    let link = folder.appendingPathComponent("link.png")
    try! files.createSymbolicLink(at: link, withDestinationURL: outside)
    [mine, again, foreign, sub, outside].forEach(age)
    let folderLink = root.appendingPathComponent("folderLink")
    try! files.createSymbolicLink(at: folderLink, withDestinationURL: folder)
    PreviewFiles.clean(folderLink)
    expect(there(mine), true, "a linked folder is left alone")
    PreviewFiles.clean(folder)
    expect([there(mine), there(again)], [false, false], "our old files go")
    expect([there(fresh), there(foreign), there(sub), there(link), there(outside)], [true, true, true, true, true],
           "new, foreign, folders, links and their targets stay")
    try! files.removeItem(at: root)
}

// Display P3 captures stay P3
let p3Screen = solid(CGColorSpace.displayP3, 0.5, 0.5, 0.5)
let p3Out = AnnotationRenderer.export(cropped: p3Screen, crop: r(0, 0, 4, 4), imageHeight: 4, scale: 1, marks: [])!
expect(p3Out.colorSpace?.name as String?, CGColorSpace.displayP3 as String, "colour space kept")

// MARK: Scrolling capture

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}

/// A BGRA picture drawn with a top-left origin, in points times `scale`.
func picture(_ width: Int, _ height: Int, _ scale: Int, _ body: (CGFloat, CGFloat) -> Void) -> [UInt8] {
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    pixels.withUnsafeMutableBytes { bytes in
        let c = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        body(CGFloat(width / scale), CGFloat(height / scale))
        NSGraphicsContext.current = nil
    }
    return pixels
}

let pageText: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]
let pageWords = "the quick brown fox jumps over a lazy dog meeting notes release plan 中文 内容 测试 invoice total build passed"
    .split(separator: " ").map(String.init)

enum Page: String, CaseIterable {
    case text, sticky, rowsNumbered, rowsIdentical, blankGaps, hugeGap, tooFast, backAndForth
    case bounce, cursorBar, video, lazy, subpixel, lateHeader
    // Part of the area does not scroll with the rest.
    case sidebar, minimap, fixedBackground
    // A chat: pictures that load late, header and input box that let what is
    // behind them show, a small animated picture.
    case lateImages, translucentBars, animated

    /// Cases that must reach the end of the page.
    var completes: Bool { ![.rowsIdentical, .blankGaps, .hugeGap, .video, .fixedBackground].contains(self) }
}

struct ScrollRun {
    var badRows = 0
    var height = 0
    var total = 0
    var partial = false
    var stale = 0
}

func scrollRun(_ kind: Page, scale: Int, seed: UInt64) -> ScrollRun {
    var random = Seeded(state: seed)
    let w = 500 * scale, h = 600 * scale, total = h * 5, row = w * 4
    var page = picture(w, total, scale) { pw, ph in
        var y: CGFloat = 12, n = 0
        while y < ph - 30 {
            n += 1
            if kind == .rowsIdentical || kind == .rowsNumbered {
                let text = kind == .rowsIdentical ? "Untitled item — no description" : "Row \(n)  status: ok"
                NSAttributedString(string: text, attributes: pageText).draw(at: CGPoint(x: 20, y: y))
                NSColor.gray.setFill()
                NSRect(x: 0, y: y + 24, width: pw, height: 1).fill()
                y += 32
            } else {
                let line = (0..<Int.random(in: 3...14, using: &random))
                    .map { _ in pageWords.randomElement(using: &random)! }.joined(separator: " ")
                NSAttributedString(string: line, attributes: pageText).draw(at: CGPoint(x: 20, y: y))
                y += 22
                if Int.random(in: 0..<8, using: &random) == 0 { y += CGFloat.random(in: 20...80, using: &random) }
                let view = CGFloat(h / scale)
                if kind == .blankGaps && Int.random(in: 0..<12, using: &random) == 0 { y += view * 0.55 }
                if kind == .hugeGap && Int.random(in: 0..<12, using: &random) == 0 { y += view * 1.3 }
            }
        }
    }
    let head = kind == .sticky || kind == .lateHeader ? 50 * scale : 0
    let foot = kind == .sticky ? 36 * scale : 0
    func band(_ height: Int, _ grey: CGFloat, _ text: String) -> [UInt8] {
        picture(w, height, scale) { pw, ph in
            NSColor(white: grey, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: pw, height: ph).fill()
            NSAttributedString(string: text, attributes: pageText).draw(at: CGPoint(x: 20, y: 8))
        }
    }
    let header = head > 0 ? band(head, 0.85, "Sticky title bar   Home  Docs  Help") : []
    let footer = foot > 0 ? band(foot, 0.9, "Type a message…") : []
    let original = page
    let bottom = total - h
    let headerBar = kind == .translucentBars ? band(44 * scale, 0.85, "Release room (5)   members   search") : []
    let footerBar = kind == .translucentBars ? band(52 * scale, 0.9, "Type a message…   send") : []
    // A fixed pane at the left; a narrow map at the right, at an eighth of the speed.
    let pane = kind == .sidebar ? 120 * scale : 0
    let map = kind == .minimap ? 50 * scale : 0
    let mapStart = w - 20 * scale - map
    let side = pane > 0 ? picture(pane, h, scale) { pw, ph in
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: pw, height: ph).fill()
        for i in 0..<12 {
            NSAttributedString(string: "Folder \(i)", attributes: pageText).draw(at: CGPoint(x: 10, y: CGFloat(10 + i * 30)))
        }
    } : []
    var loaded = false

    let pictures = kind == .lateImages ? [h * 9 / 10, h * 22 / 10, h * 37 / 10] : []
    let pictureHeight = h / 4
    var seenAt: [Int: Int] = [:]
    func paint(_ top: Int, _ value: (Int, Int) -> Int) {
        for py in top..<top + pictureHeight {
            for px in 40 * scale..<w * 2 / 3 {
                let v = UInt8(truncatingIfNeeded: value(px / scale, py / scale))
                for c in 0..<3 { page[py * row + px * 4 + c] = v }
            }
        }
    }

    for top in pictures { paint(top) { _, _ in 210 } }
    let boxed = page

    func fill(_ pixels: inout [UInt8], _ x: Range<Int>, _ y: Range<Int>, _ value: (Int, Int) -> Int) {
        for py in y {
            for px in x {
                let v = UInt8(truncatingIfNeeded: value(px, py))
                pixels[py * row + px * 4] = v
                pixels[py * row + px * 4 + 1] = v
                pixels[py * row + px * 4 + 2] = v
            }
        }
    }
    func frame(_ y: Int, _ tick: Int, between: Bool) -> ScrollFrame {
        var p = [UInt8](repeating: 255, count: h * row)
        for line in 0..<h where line + y >= 0 && line + y < total {
            p.replaceSubrange(line * row..<(line + 1) * row, with: page[(line + y) * row..<(line + y + 1) * row])
        }
        // A position between pixels blends neighbouring rows.
        if between { for i in 0..<(h - 1) * row { p[i] = UInt8((Int(p[i]) + Int(p[i + row])) / 2) } }
        if head > 0 && (kind == .sticky || y > h / 2) { p.replaceSubrange(0..<head * row, with: header) }
        if foot > 0 { p.replaceSubrange((h - foot) * row..<h * row, with: footer) }
        // Bars that let the page behind show through.
        if kind == .translucentBars {
            for (top, bar) in [(0, headerBar), (h - footerBar.count / row, footerBar)] {
                for i in 0..<bar.count where i % 4 != 3 {
                    p[top * row + i] = UInt8((Int(bar[i]) * 8 + Int(p[top * row + i]) * 2) / 10)
                }
            }
        }
        if kind == .animated {
            let side = 18 * scale
            for start in [h * 6 / 10, h * 19 / 10, h * 33 / 10] where start - y >= 0 && start - y + side < h {
                fill(&p, 300 * scale..<300 * scale + side, start - y..<start - y + side) { x, line in
                    (x / (3 * scale) + line / (3 * scale) + tick) % 3 * 100
                }
            }
        }
        if pane > 0 {
            for line in 0..<h {
                p.replaceSubrange(line * row..<line * row + pane * 4, with: side[line * pane * 4..<(line + 1) * pane * 4])
            }
        }
        if map > 0 {
            fill(&p, mapStart..<mapStart + map, 0..<h) { x, line in
                let n = (line + max(0, y) / 8) / (2 * scale)
                return (n * 7919 + x / (3 * scale) * 104729) % 13 < 6 ? 90 : 245
            }
        }
        // Stripes behind the text that stay where they are.
        if kind == .fixedBackground {
            for line in 0..<h {
                for x in 0..<w where p[line * row + x * 4 + 1] > 250 && (x + line) / (23 * scale) % 2 == 0 {
                    for c in 0..<3 { p[line * row + x * 4 + c] = 215 }
                }
            }
        }
        if kind == .cursorBar {
            if tick % 2 == 0 { fill(&p, 200 * scale..<202 * scale, h / 3..<h / 3 + 18 * scale) { _, _ in 0 } }
            let thumb = max(0, min(y, bottom)) * (h - h / 6) / bottom
            fill(&p, w - 10 * scale..<w - 3 * scale, thumb..<thumb + h / 6) { _, _ in 120 }
        }
        if kind == .video { fill(&p, w / 3..<w / 3 + w / 4, h / 2..<h / 2 + h / 5) { x, y in x * 7 + y * 3 + tick * 53 } }
        return p.withUnsafeBytes {
            ScrollFrame(bgra: $0.baseAddress!, width: w, height: h, bytesPerRow: row, scale: CGFloat(scale))
        }
    }

    var canvas = ScrollCanvas(first: frame(0, 0, between: false), scale: CGFloat(scale))
    var y = 0, tick = 0, good = 0, stuck = 0, refused = 0
    func feed(_ new: Int, between: Bool = false) {
        tick += 1
        y = new
        for top in pictures where top < y + h && top + pictureHeight > y {
            if seenAt[top] == nil { seenAt[top] = tick }
            if tick - seenAt[top]! == 3 { paint(top) { x, line in x + line * 3 } }
        }
        if kind == .lazy && !loaded && y > h {     // an image arrives low in the view
            loaded = true
            fill(&page, w / 8..<w / 2, y + h * 3 / 4..<y + h * 3 / 4 + h / 8) { x, y in x / 3 + y / 2 }
        }
        if case .unsure = canvas.add(frame(y, tick, between: between)) { refused += 1 }
    }
    while y < bottom && stuck < 6 {
        let before = refused
        let step = Int.random(in: 4...(h * 2 / 5), using: &random)
        if kind == .tooFast && Int.random(in: 0..<6, using: &random) == 0 {
            let back = y
            feed(min(bottom, y + h * 13 / 10))
            feed(min(bottom, back + h / 6))
        } else if kind == .backAndForth && Int.random(in: 0..<4, using: &random) == 0 {
            feed(max(0, y - step))
            feed(min(bottom, y + step + step / 2))
        } else if kind == .subpixel && Int.random(in: 0..<3, using: &random) == 0 {
            feed(min(bottom, y + step), between: true)
        } else {
            feed(min(bottom, y + step))
        }
        // Told to scroll back, the user goes near the last good place.
        if refused > before {
            stuck += 1
            feed(min(bottom, good + h / 10))
            if refused > before + 1 { feed(good) } else { good = y }
        } else {
            good = y
            stuck = 0
        }
    }
    if kind == .bounce { for over in [h / 12, h / 6, h / 10, h / 30, 0] { feed(bottom + over) } }
    feed(y)

    let image = canvas.image(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let out = [UInt8](image.dataProvider!.data! as Data)
    var run = ScrollRun(height: image.height, total: total)
    run.partial = canvas.partial
    let compared = w - 20 * scale
    func differs(_ line: Int, _ source: [UInt8], _ sourceLine: Int) -> Bool {
        var n = 0
        for x in pane..<(map > 0 ? mapStart : compared) where abs(Int(out[line * row + x * 4 + 1]) - Int(source[sourceLine * row + x * 4 + 1])) > 12 {
            n += 1
        }
        return n > 6 * scale
    }
    if kind == .fixedBackground {
        // There is no true page to compare with: nothing at all may be added.
        run.badRows = image.height - h
        return run
    }
    // The fixed pane of the first view is left as it was.
    if pane > 0 {
        for line in 0..<h where out[line * row..<line * row + pane * 4] != side[line * pane * 4..<(line + 1) * pane * 4] {
            run.badRows += 1
        }
    }
    for line in 0..<min(image.height, total) {
        if kind == .translucentBars && (line < 44 * scale || line >= image.height - 52 * scale) { continue }
        if kind == .animated && [h * 6 / 10, h * 19 / 10, h * 33 / 10].contains(where: { line >= $0 && line < $0 + 18 * scale }) { continue }
        if head > 0 && kind == .sticky && line < head { if differs(line, header, line) { run.badRows += 1 } }
        else if foot > 0 && line >= image.height - foot {
            if differs(line, footer, line - (image.height - foot)) { run.badRows += 1 }
        } else if differs(line, page, line) {
            // Content that loaded late may be kept as first seen.
            if kind == .lateImages && !differs(line, boxed, line) {
                run.stale += 1      // still the grey box: old, not wrong
            } else if kind != .lazy || differs(line, original, line) { run.badRows += 1 }
        }
    }
    if image.height > total { run.badRows += image.height - total }
    return run
}

for scale in [1, 2] {
    for kind in Page.allCases {
        let run = scrollRun(kind, scale: scale, seed: 7)
        // A moving picture inside the page cannot match the still truth.
        let allowed = kind == .video ? 600 * scale : 0
        expect(run.badRows <= allowed, true, "scroll \(kind) \(scale)x: no wrong joins (\(run.badRows) bad rows)")
        if kind == .sidebar || kind == .minimap {
            expect(run.partial, true, "scroll \(kind) \(scale)x: says part does not scroll")
        } else if kind == .text {
            expect(run.partial, false, "scroll \(kind) \(scale)x: all of it scrolls")
        }
        // A picture passed in one big step, on screen once, may stay a box.
        expect(run.stale <= 150 * scale, true, "scroll \(kind) \(scale)x: at most one picture left as a box (\(run.stale))")
        if kind.completes {
            expect(run.height, run.total, "scroll \(kind) \(scale)x: reaches the end")
        }
    }
}

// A frame of horizontal bars, `offset` rows down an endless irregular page.
func bars(_ offset: Int, width: Int = 200, height: Int = 300) -> ScrollFrame {
    var p = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        var g = Seeded(state: UInt64(y + offset))
        for _ in 0..<3 { _ = g.next() }
        for x in 0..<width where (g.next() >> 7) & 1 == 1 {
            for c in 0..<3 { p[(y * width + x) * 4 + c] = 0 }
        }
    }
    return p.withUnsafeBytes {
        ScrollFrame(bgra: $0.baseAddress!, width: width, height: height, bytesPerRow: width * 4, scale: 1)
    }
}

do {
    expect(ScrollTuning.maxRows(width: 1000), 65_500, "height limit")
    expect(ScrollTuning.maxRows(width: 3000), 33_333, "pixel limit")
    var canvas = ScrollCanvas(first: bars(0), scale: 1, maxRows: 500)
    expect(canvas.add(bars(100)), .added(changed: 250, atLimit: false), "below the limit")
    expect(canvas.height, 400, "height grows by the shift")
    expect(canvas.add(bars(200)), .added(changed: 350, atLimit: true), "limit reached")
    expect(canvas.height, 500, "never past the limit")
    _ = canvas.add(bars(300))
    expect([canvas.height, canvas.store.count], [500, 500], "nothing added after the limit")
    expect(canvas.add(bars(5000)), .unsure(.noFit), "an unrelated frame adds nothing")

    // Padded rows are read correctly.
    let tight = bars(0, width: 100, height: 120)
    var padded = [UInt8](repeating: 7, count: (100 * 4 + 48) * 120)
    for y in 0..<120 { padded.replaceSubrange(y * 448..<y * 448 + 400, with: tight.bgra[y * 400..<(y + 1) * 400]) }
    let read = padded.withUnsafeBytes {
        ScrollFrame(bgra: $0.baseAddress!, width: 100, height: 120, bytesPerRow: 448, scale: 1)
    }
    expect(read.bgra == tight.bgra && read.rows.grey == tight.rows.grey, true, "row padding dropped")

    var preview = ScrollPreview(sourceWidth: 200, width: 100)
    var small = ScrollCanvas(first: bars(0), scale: 1)
    preview.update(from: small, changed: 0)
    expect([preview.width, preview.height], [100, 150], "preview size")
    if case .added(let changed, _) = small.add(bars(60)) { preview.update(from: small, changed: changed) }
    expect(preview.height, small.store.count / 2, "preview follows")
    expect(preview.tail(rows: 40, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)?.height, 40, "preview tail")
}

do {
    // A list scrolling inside a still page, too narrow to be trusted.
    func inset(_ offset: Int, width list: Int) -> ScrollFrame {
        let still = bars(9000, width: 200), moving = bars(offset, width: 200)
        var p = still.bgra
        for y in 0..<300 { p.replaceSubrange(y * 800..<y * 800 + list * 4, with: moving.bgra[y * 800..<y * 800 + list * 4]) }
        return p.withUnsafeBytes {
            ScrollFrame(bgra: $0.baseAddress!, width: 200, height: 300, bytesPerRow: 800, scale: 1)
        }
    }
    var narrow = ScrollCanvas(first: inset(0, width: 48), scale: 1)
    expect(narrow.add(inset(60, width: 48)), .unsure(.noFit), "a narrow moving part adds nothing")
    var wide = ScrollCanvas(first: inset(0, width: 128), scale: 1)
    expect(wide.add(inset(60, width: 128)), .added(changed: 210, atLimit: false), "a wide moving part is followed")
    // Plenty of detail that does not fit is not called a lack of detail.
    var double = ScrollCanvas(first: bars(0, width: 400, height: 600), scale: 2)
    expect(double.add(bars(5000, width: 400, height: 600)), .unsure(.noFit), "unrelated frame at 2x")
}

// Chat cases, at both scales, checked frame by frame.
for scale in [1, 2] {
    let w = 400 * scale, h = 500 * scale, row = w * 4
    // A page whose lines are all different.
    func page(_ lines: Int, seed: UInt64) -> [UInt8] {
        picture(w, lines, scale) { pw, ph in
            var random = Seeded(state: seed), y: CGFloat = 6
            while y < ph - 16 {
                let line = (0..<Int.random(in: 3...9, using: &random)).map { _ in pageWords.randomElement(using: &random)! }
                NSAttributedString(string: line.joined(separator: " "), attributes: pageText).draw(at: CGPoint(x: 20, y: y))
                y += 22
            }
        }
    }
    let long = page(h * 3, seed: 21)
    func view(_ source: [UInt8], _ y: Int) -> [UInt8] { Array(source[y * row..<(y + h) * row]) }
    func frame(_ p: [UInt8]) -> ScrollFrame {
        p.withUnsafeBytes { ScrollFrame(bgra: $0.baseAddress!, width: w, height: h, bytesPerRow: row, scale: CGFloat(scale)) }
    }
    func box(_ p: inout [UInt8], _ lines: Range<Int>, _ value: (Int, Int) -> Int) {
        for y in lines {
            for x in 40 * scale..<250 * scale {
                for c in 0..<3 { p[y * row + x * 4 + c] = UInt8(truncatingIfNeeded: value(x / scale, y / scale)) }
            }
        }
    }
    func output(_ canvas: ScrollCanvas) -> [UInt8] {
        var copy = canvas
        return [UInt8](copy.image(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!.dataProvider!.data! as Data)
    }
    let shift = 40 * scale

    // A picture loads between two frames, with and without movement.
    var waiting = long
    box(&waiting, 200 * scale..<310 * scale) { _, _ in 210 }
    var loaded = long
    box(&loaded, 200 * scale..<310 * scale) { x, y in x + y * 3 }
    for moved in [0, shift] {
        var canvas = ScrollCanvas(first: frame(view(waiting, 0)), scale: CGFloat(scale))
        _ = canvas.add(frame(view(waiting, shift)))
        let step = canvas.add(frame(view(loaded, shift + moved)))
        if case .added = step {} else { expect("\(step)", "added", "late picture \(scale)x, moved \(moved)") }
        let out = output(canvas)
        expect(out.count / row, h + shift + moved, "late picture \(scale)x: height, moved \(moved)")
        expect(out == Array(loaded[0..<out.count]), true, "late picture \(scale)x: newer pixels, moved \(moved)")
    }

    // Most of the view changed: too little around the block to trust.
    var buried = long
    box(&buried, 50 * scale..<470 * scale) { x, y in x * 5 + y * 7 }
    var thin = ScrollCanvas(first: frame(view(long, 0)), scale: CGFloat(scale))
    expect(thin.add(frame(view(buried, shift))), .unsure(.noFit), "block with little around it \(scale)x")

    // A picture that takes no room until it loads pushes the rest down.
    func pushed(at line: Int) -> [UInt8] {
        var picture = [UInt8](repeating: 255, count: 90 * scale * row)
        box(&picture, 0..<90 * scale) { x, y in x + y * 3 }
        var all: [UInt8] = Array(long[0..<line * row])
        all += picture
        all += long[(line * row)...]
        return all
    }
    // Low in the view: the part above ties it to what is there.
    let low = pushed(at: 350 * scale)
    var moved = ScrollCanvas(first: frame(view(long, 0)), scale: CGFloat(scale))
    _ = moved.add(frame(view(low, shift)))
    let tied = output(moved)
    expect(tied == Array(low[0..<tied.count]), true, "layout moved low \(scale)x: no wrong join")
    expect(tied.count / row, h + shift, "layout moved low \(scale)x: joined")
    // Near the top: nothing to tie to.
    var high = ScrollCanvas(first: frame(view(long, 0)), scale: CGFloat(scale))
    let step = high.add(frame(view(pushed(at: shift + 20 * scale), shift)))
    if case .added = step {
        let out = output(high)
        expect(out == Array(pushed(at: shift + 20 * scale)[0..<out.count]), true, "layout moved high \(scale)x: no wrong join")
        expect("\(step)", "unsure", "layout moved high \(scale)x: refused")
    }

    // The same lines every 100 points: two shifts are equally good.
    let tile = page(100 * scale, seed: 3)
    let repeated = Array((0..<12).flatMap { _ in tile })
    var twice = ScrollCanvas(first: frame(view(repeated, 0)), scale: CGFloat(scale))
    expect(twice.add(frame(view(repeated, shift))), .unsure(.ambiguous), "two equally good shifts \(scale)x")
}

do {
    for end in ScrollEnd.allCases {
        let lifecycle = ScrollLifecycle()
        var released: [String] = []
        lifecycle.hold { released.append("windows") }
        lifecycle.hold { released.append("stream") }
        lifecycle.hold { released.append("keys") }
        expect([lifecycle.finish(end), lifecycle.finish(.done), lifecycle.finish(end)], [true, false, false],
               "\(end): finishes once")
        expect(released, ["keys", "stream", "windows"], "\(end): everything given back once, keys first")
        lifecycle.hold { released.append("late") }
        expect(released.last, "late", "\(end): a late resource is given back at once")
        expect(end.keeps, end != .cancel && end != .quit, "\(end): keeps")
    }
    var dropped = 0
    do { let lifecycle = ScrollLifecycle(); lifecycle.hold { dropped += 1 } }
    expect(dropped, 1, "a dropped session still releases")

    var done: [Int] = []
    let gate = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
    let box = ScrollMailbox<Int> { n in
        done.append(n)
        if n == 1 { started.signal(); gate.wait() }
    }
    box.submit(1)
    started.wait()
    (2...5).forEach(box.submit)
    var replaced = -1
    box.close(discard: false) { replaced = $0 }
    box.submit(6)
    gate.signal()
    box.wait()
    expect(done, [1, 5], "one match at a time, newest waiting frame only, late ignored")
    expect(replaced, 3, "replaced frames counted")

    var summary = ScrollSummary()
    summary.started = 100
    summary.note(.unsure(.noFit), at: 101, milliseconds: 4)
    summary.note(.unsure(.ambiguous), at: 102, milliseconds: 9)
    summary.note(.added(changed: 0, atLimit: false), at: 103.5, milliseconds: 2)
    summary.note(.still, at: 104, milliseconds: 3)
    summary.close(.done, at: 110)
    expect([summary.seen, summary.accepted, summary.still], [4, 1, 1], "summary counts")
    expect(summary.refused, ["noFit": 1, "ambiguous": 1], "refusal reasons")
    expect([summary.longestPause, summary.seconds, summary.matchMsMax], [2.5, 10, 9], "pause and times")

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("scroll-log-\(UUID().uuidString)/log.json")
    for i in 0..<25 {
        summary.width = i
        try! ScrollLog.append(summary, to: url)
    }
    let kept = try! JSONDecoder().decode([ScrollSummary].self, from: Data(contentsOf: url))
    expect([kept.count, kept.first!.width, kept.last!.width], [20, 5, 24], "log keeps the newest twenty")
    let entry = (try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]])[0]
    expect(entry.filter { $0.value is String }.map(\.key), ["ended"], "only numbers and the end reason")
    try! FileManager.default.removeItem(at: url.deletingLastPathComponent())
}

do {
    let one = G.streamSource(r(10, 20, 100, 50), screenFrame: primary, imageWidth: 1440, imageHeight: 900)!
    expect(one.rect, r(10, 830, 100, 50), "stream rect 1x")
    expect([one.width, one.height], [100, 50], "stream size 1x")
    let two = G.streamSource(r(10.3, 20.3, 100, 50), screenFrame: primary, imageWidth: 2880, imageHeight: 1800)!
    expect(two.rect, r(10, 829.5, 100.5, 50.5), "stream rect 2x on whole pixels")
    expect([two.width, two.height], [201, 101], "stream size 2x")
    let l = G.streamSource(r(-1900, -90, 100, 50), screenFrame: left, imageWidth: 1920, imageHeight: 1080)!
    expect(l.rect, r(20, 1020, 100, 50), "display left of the primary")
    let u = G.streamSource(r(110, 1570, 40, 50), screenFrame: above, imageWidth: 2560, imageHeight: 1440)!
    expect(u.rect, r(10, 0, 40, 50), "display above the primary")
    expect([u.width, u.height], [80, 100], "pixels on the 2x display above")

    let bar = CGSize(width: 196, height: 440), screen = r(0, 0, 1440, 875)
    for (name, area, outside) in [("right", r(100, 300, 600, 500), true), ("left", r(900, 300, 530, 500), true),
                                  ("below", r(20, 500, 1400, 370), false), ("full", screen, false),
                                  ("tiny corner", r(1360, 0, 80, 120), true)] {
        let frame = CGRect(origin: G.barOrigin(area: area, bar: bar, container: screen), size: bar)
        expect(screen.contains(frame), true, "bar \(name) on the display")
        if outside { expect(frame.intersects(area), false, "bar \(name) outside the area") }
    }
}

// MARK: Result panel logic

@MainActor
final class FakeResult: ResultEffects {
    var format: ImageFormat = .jpg
    var log: [String] = []
    var data: Data? = Data(count: 10)
    var copies = true
    var saved: URL? = URL(fileURLWithPath: "/tmp/x.jpg")
    var openError: Error?
    var discard = true
    /// Held back when `later` is set, to press again while busy.
    var later = false
    var pending: (() -> Void)?
    var during: (() -> Void)?
    func encode(_ format: ImageFormat, done: @escaping @MainActor (Data?) -> Void) {
        log.append("encode \(format.rawValue)")
        let data = self.data
        if later { pending = { MainActor.assumeIsolated { done(data) } } } else { done(data) }
    }
    func copy(_ data: Data) -> Bool { log.append("copy"); return copies }
    func save(_ data: Data, format: ImageFormat, done: @escaping @MainActor (URL?) -> Void) {
        log.append("save \(format.rawValue)")
        done(saved)
    }
    func openInPreview(_ data: Data, format: ImageFormat, done: @escaping @MainActor (Error?) -> Void) {
        log.append("open \(format.rawValue)")
        done(openError)
    }
    func recognizeText() { log.append("text") }
    var picks = true
    var result: ShareResult? = .shared
    var finishShare: (@MainActor (ShareResult) -> Void)?
    func share(_ data: Data, format: ImageFormat, chose: @escaping @MainActor (Bool) -> Void,
               done: @escaping @MainActor (ShareResult) -> Void) {
        log.append("share \(format.rawValue)")
        chose(picks)
        finishShare = done
        if picks, let result { done(result) }
    }
    func confirmDiscard() -> Bool { log.append("ask"); during?(); return discard }
    func delivered(file: URL?) { log.append(file == nil ? "done copy" : "done save") }
    func signal() { log.append("signal") }
    func remember() { log.append("remember") }
    func close(restoreFocus: Bool) { log.append(restoreFocus ? "close+focus" : "close") }
    func takeFocus() { log.append("focus") }
    func refresh() {}
}

MainActor.assumeIsolated {
    @MainActor func panel(limit: Int = 100, _ set: (FakeResult) -> Void = { _ in }) -> (ResultFlow, FakeResult) {
        let fake = FakeResult()
        set(fake)
        return (ResultFlow(effects: fake, copyLimit: limit), fake)
    }
    var (flow, fake) = panel()
    flow.press(.copy)
    expect(fake.log, ["encode png", "copy", "done copy", "remember", "close+focus"], "Copy: PNG, notify, close, focus")
    flow.press(.save)
    expect(fake.log.count, 5, "nothing after closing")

    (flow, fake) = panel()
    flow.press(.save)
    expect(fake.log, ["encode jpg", "save jpg", "done save", "remember", "close+focus"], "Save closes")

    (flow, fake) = panel { $0.saved = nil }
    flow.press(.save)
    expect(fake.log, ["encode jpg", "save jpg", "focus"], "cancelled or failed save stays, takes focus")
    expect([flow.closed, flow.busy, flow.delivered], [false, false, false], "and the image is kept")
    flow.press(.save)
    expect(fake.log.count, 6, "can try again")

    (flow, fake) = panel()
    flow.press(.preview)
    expect(fake.log, ["encode jpg", "open jpg", "signal", "remember"], "Preview: format setting, stays, no notification")
    flow.requestClose()
    expect(fake.log.suffix(1), ["close+focus"], "no question after Preview")

    (flow, fake) = panel { $0.picks = false }
    flow.press(.share)
    expect(fake.log, ["encode jpg", "share jpg", "focus"], "share menu cancelled: stays, takes focus")
    expect([flow.closed, flow.busy, flow.delivered], [false, false, false], "and is not delivered")
    flow.requestClose()
    expect(fake.log.suffix(2), ["ask", "close+focus"], "so closing still asks")

    (flow, fake) = panel()
    flow.press(.share)
    expect(fake.log, ["encode jpg", "share jpg", "signal", "remember"], "shared: stays, no notification")
    expect([flow.closed, flow.busy, flow.delivered], [false, false, true], "delivered")
    flow.requestClose()
    expect(fake.log.suffix(1), ["close+focus"], "no question after sharing")

    (flow, fake) = panel { $0.result = nil }
    flow.press(.share)
    expect([flow.busy, flow.delivered], [false, false], "usable while the service is still working")
    fake.finishShare?(.cancelled)
    expect(flow.delivered, false, "a service that was cancelled delivers nothing")
    fake.finishShare?(.failed("no"))
    expect(flow.message, .shareFailed("no"), "failure is said, Save is there")
    expect([flow.closed, flow.delivered], [false, false], "stays, not delivered")

    (flow, fake) = panel { $0.openError = CocoaError(.fileNoSuchFile) }
    flow.press(.preview)
    expect([flow.closed, flow.delivered], [false, false], "Preview failure stays")
    if case .previewFailed = flow.message { expect(true, true, "says Preview failed") }
    else { expect(true, false, "says Preview failed") }

    (flow, fake) = panel()
    flow.press(.text)
    expect(fake.log, ["text", "signal", "remember"], "Text: stays, no notification, no clipboard")
    flow.requestClose()
    expect(fake.log.suffix(2), ["ask", "close+focus"], "Text alone still asks")

    (flow, fake) = panel()
    flow.press(.discard)
    expect(fake.log, ["close+focus"], "Discard closes without asking")

    (flow, fake) = panel { $0.discard = false }
    flow.press(.close)
    expect(fake.log, ["ask"], "Esc asks and can be refused")
    expect([flow.closed, flow.busy], [false, false], "stays")
    fake.discard = true
    flow.press(.close)
    expect(fake.log, ["ask", "ask", "close+focus"], "Esc asks, then discards")

    (flow, fake) = panel()
    fake.during = { [unowned flow] in MainActor.assumeIsolated { flow.press(.copy); flow.requestClose() } }
    flow.requestClose()
    expect(fake.log, ["ask", "close+focus"], "presses during the question are ignored")

    (flow, fake) = panel { $0.discard = false }
    expect(flow.replace(), false, "a new capture asks; refused keeps this one")
    fake.discard = true
    expect(flow.replace(), true, "accepted")
    expect(fake.log, ["ask", "ask", "close"], "replaced without moving focus")
    (flow, fake) = panel()
    flow.press(.preview)
    expect(flow.replace(), true, "replaced without a question once opened")
    expect(fake.log.contains("ask"), false, "no question")

    (flow, fake) = panel { $0.later = true }
    flow.press(.copy)
    for button in ResultButton.allCases { flow.press(button) }
    flow.requestClose()
    expect(flow.replace(), false, "not replaced while working")
    expect(fake.log, ["encode png"], "double presses blocked while encoding")
    expect(flow.work, .copying, "progress state")
    fake.pending?()
    expect(fake.log.filter { $0 == "copy" }.count, 1, "one copy")

    (flow, fake) = panel(limit: 9)
    flow.press(.copy)
    expect(fake.log, ["encode png"], "too large: clipboard untouched")
    expect(flow.message, .copyTooLarge, "says so")
    expect(flow.closed, false, "stays")
    (flow, fake) = panel(limit: 10)
    flow.press(.copy)
    expect(fake.log.contains("copy"), true, "at the limit it copies")

    (flow, fake) = panel { $0.copies = false }
    flow.press(.copy)
    expect([flow.message == .copyFailed, flow.closed, fake.log.contains("done copy")], [true, false, false], "copy failure")

    (flow, fake) = panel { $0.data = nil }
    flow.press(.save)
    expect(flow.message, .encodeFailed(.jpg), "encoding failed")
    expect(flow.saveFormat, .png, "offers the other format")
    fake.data = Data(count: 1)
    flow.press(.save)
    expect(fake.log, ["encode jpg", "encode png", "save png", "done save", "remember", "close+focus"], "saved as the other")

    // Nothing but Copy touches the clipboard.
    for button in ResultButton.allCases where button != .copy {
        (flow, fake) = panel()
        flow.press(button)
        flow.requestClose()
        expect(fake.log.contains("copy"), false, "no clipboard change: \(button)")
    }

    func key(_ c: String, _ code: UInt16 = 0, command: Bool = false, other: Bool = false) -> ResultKey? {
        ResultKey.from(characters: c, keyCode: code, command: command, otherModifiers: other)
    }
    expect([key("c", command: true), key("s", command: true), key("p"), key("o"), key("\u{1b}", 53), key("w", command: true)],
           [.button(.copy), .button(.save), .button(.preview), .button(.text), .close, .close], "panel keys")
    expect([key("c"), key("s"), key("p", command: true), key("\r", 36), key(" ", 49), key("c", command: true, other: true)],
           [nil, nil, nil, nil, nil, nil], "other keys, Return and Space do nothing")
}

// MARK: Waiting for the first movement

do {
    let displays = [DisplayGeometry(frame: r(0, 0, 1440, 900), pixel: 1),
                    DisplayGeometry(frame: r(1440, 0, 1280, 800), pixel: 0.5)]
    let start = CGPoint(x: 100, y: 100)
    func waiting() -> SelectionState {
        var state = SelectionState(displays: displays)
        state.waitForMovement(from: start)
        return state
    }
    var state = waiting()
    expect([state.isWaitingForMovement, state.hasSomethingToClear], [true, false], "starts waiting, nothing to clear")
    expect([state.pointerIs(at: start), state.pointerIs(at: start)], [false, false], "events without movement do not count")
    expect(state.isWaitingForMovement, true, "still waiting")
    expect(state.pointerIs(at: CGPoint(x: 101, y: 100)), true, "1 pixel at 1x")
    expect([state.isWaitingForMovement, state.pointerIs(at: start)], [false, true], "and it stays left, also back at the start")
    state = waiting()
    expect(state.pointerIs(at: CGPoint(x: 100, y: 99.5)), true, "half a point at 2x")
    state = waiting()
    expect(state.pointerIs(at: CGPoint(x: 1500, y: 100)), true, "movement on another display")

    state = waiting()
    state.press(at: start, display: 0)
    expect(state.isWaitingForMovement, false, "a press ends it")
    state.release(at: start, window: r(50, 50, 200, 200))
    expect(state.rect, r(50, 50, 200, 200), "click without movement picks the window")
    state.clear()
    expect([state.isWaitingForMovement, state.pointerIs(at: start)], [false, true], "clearing does not bring it back")
    state = waiting()
    state.press(at: start, display: 0)
    state.drag(to: CGPoint(x: 200, y: 180))
    expect([state.isWaitingForMovement, state.isDrawingNew], [false, true], "drag without movement first")
    expect(state.rect, r(100, 100, 100, 80), "selects")
    state = waiting()
    state.select(displays[0].frame, display: 0)
    expect(state.isWaitingForMovement, false, "F or R ends it")
}

// MARK: Thumbnail

do {
    expect([Thumbnail.size(width: 1500, height: 30_000, wanted: 600).width, Thumbnail.size(width: 1500, height: 30_000, wanted: 600).height], [600, 12_000], "thumbnail size")
    expect(Thumbnail.size(width: 200, height: 1000, wanted: 600).width, 200, "never wider than the image")
    let long = Thumbnail.size(width: 600, height: 65_500, wanted: 600)
    expect(long.width * long.height <= Thumbnail.maxPixels, true, "very long one reduced more")
    // Red on top, blue below, in slices, top first.
    let w = 100, h = 9000
    var p = [UInt8](repeating: 255, count: w * h * 4)
    for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; p[i] = y < h / 2 ? 0 : 255; p[i + 1] = 0; p[i + 2] = y < h / 2 ? 255 : 0 } }
    let image = ScrollCanvas.image(Data(p), width: w, height: h, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let slices = Thumbnail.slices(image, wanted: 50)
    expect(slices.map(\.height), [2000, 2000, 500], "slices")
    expect(slices.map(\.width), [50, 50, 50], "slice width")
    func red(_ image: CGImage) -> Bool {
        let data = image.dataProvider!.data! as Data
        return data[2] > 200 && data[0] < 50
    }
    expect([red(slices[0]), red(slices[2])], [true, false], "top slice first")
}

// MARK: Text from tall images

do {
    let t = TextTiles.tiles(width: 1500, height: 30_000)
    expect(t.allSatisfy { $0.height == 2000 }, true, "tile height")
    expect([t.first!.minY, t.last!.maxY], [0, 30_000], "tiles cover the image")
    expect(zip(t, t.dropFirst()).allSatisfy { $0.maxY - $1.minY >= CGFloat(TextTiles.overlap) && $1.minY > $0.minY }, true, "overlaps")
    expect(TextTiles.tiles(width: 1500, height: 900), [r(0, 0, 1500, 900)], "one tile")
    expect(TextTiles.tiles(width: 100, height: 3000).first!.height, 800, "narrow images get shorter tiles")

    let two = [r(0, 0, 500, 2000), r(0, 1760, 500, 2000)], h = 3760
    func line(_ s: String, top: CGFloat, height: CGFloat = 40) -> TextPiece {
        TextPiece(string: s, box: r(20, CGFloat(h) - top - height, 200, height))
    }
    func merged(_ a: [TextPiece], _ b: [TextPiece]) -> [String] {
        TextTiles.merged([a, b], tiles: two, height: h).sorted { $0.box.midY > $1.box.midY }.map(\.string)
    }
    expect(merged([line("same", top: 1850)], [line("same", top: 1852)]), ["same"], "seen twice, kept once")
    expect(merged([line("ok", top: 1800), line("ok", top: 1850)], [line("ok", top: 1801), line("ok", top: 1851)]),
           ["ok", "ok"], "a message sent twice stays twice")
    expect(merged([line("cut", top: 1975, height: 25)], [line("whole", top: 1975)]), ["whole"], "the whole one wins")
    expect(merged([line("whole", top: 1745)], [line("cut", top: 1760, height: 25)]), ["whole"], "cut at the top of the next")
    expect(merged([line("reading A", top: 1850)], [line("reading B", top: 1851)]).count, 1, "same place read differently")
}

/// Six digits for line `i`, very unlike those of its neighbours, so one misread
/// digit cannot pass for another line.
func tallCode(_ i: Int) -> Int { 100_000 + (i + 1) * 48_271 % 900_000 }

/// A tall page of chat-like lines, 2 px per point. Each line has its number;
/// now and then the same short message comes twice in a row.
func tallPage(_ make: (Int) -> String, repeated: String, rows: Int, pitch: CGFloat) -> (CGImage, [String]) {
    let width = 500, height = Int(CGFloat(rows) * pitch) + 40
    let c = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.scaleBy(x: 2, y: 2)
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    var lines: [String] = []
    for i in 0..<rows {
        // Pairs sit across every tile's overlap as well as inside tiles.
        lines.append(i % 9 == 4 || i % 9 == 5 ? repeated : make(i))
        NSAttributedString(string: lines[i], attributes: [.font: NSFont.systemFont(ofSize: 16),
                                                          .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 16, y: CGFloat(height) - 40 - CGFloat(i) * pitch))
    }
    NSGraphicsContext.current = nil
    return (c.makeImage()!, lines)
}

do {
    let pages: [(String, (Int) -> String, String)] = [
        ("English", { "Order \(tallCode($0)) has left the warehouse today" }, "Sounds good, thanks"),
        ("Chinese", { "第\(tallCode($0))号订单今天已经从仓库发出" }, "好的，没有问题"),
        ("mixed", { "订单 \(tallCode($0)) 已经在 Sydney 仓库 shipped" }, "OK 没有问题 thanks")
    ]
    /// Letters and digits only: punctuation width is Vision's choice.
    func bare(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    for (name, make, repeated) in pages {
        // 30 pt apart at 2x: about 15,000 px.
        let (image, lines) = tallPage(make, repeated: repeated, rows: 250, pitch: 30)
        var steps: [(Int, Int)] = []
        let lock = NSLock()
        let start = Date()
        let text = (try? TextRecognizer.tallText(in: image, cancel: TextCancel()) { done, total in
            lock.withLock { steps.append((done, total)) }
        }) ?? "<failed>"
        let got = text.split(separator: "\n").map { bare(String($0)) }
        // Lines are compared in order: a lost or doubled one puts another
        // line's digits in its place. One digit may be misread by Vision.
        let wrong = zip(got, lines.map(bare)).map { pair -> Int in
            let a = pair.0.filter(\.isNumber), b = pair.1.filter(\.isNumber)
            return a.count == b.count ? zip(a, b).filter { $0 != $1 }.count : 6
        }
        let misplaced = wrong.filter { $0 > 1 }.count, misread = wrong.filter { $0 == 1 }.count
        let wanted = lines.filter { $0 == repeated }.count
        let repeats = got.filter { $0 == bare(repeated) }.count
        let exact = zip(got, lines.map(bare)).filter { $0 == $1 }.count
        print("tall \(name): \(image.width)x\(image.height), \(TextTiles.tiles(width: image.width, height: image.height).count) tiles, \(got.count)/\(lines.count) lines, \(misplaced) out of place, \(misread) with a digit misread, repeats \(repeats)/\(wanted), exact \(exact), \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        expect(got.count, lines.count, "tall \(name): line count")
        expect(misplaced, 0, "tall \(name): none lost or doubled")
        expect(repeats, wanted, "tall \(name): repeated messages kept")
        expect(!steps.isEmpty && steps.map(\.0) == Array(1..<steps.count + 1) && steps.last.map { $0.0 == $0.1 } == true, true, "tall \(name): progress \(steps.last ?? (0, 0))")
        expect(zip(steps, steps.dropFirst()).allSatisfy { Double($0.0) / Double($0.1) <= Double($1.0) / Double($1.1) }, true, "tall \(name): progress never goes back")
    }
    let (image, _) = tallPage(pages[0].1, repeated: "x", rows: 250, pitch: 30)
    let cancel = TextCancel()
    var reads = 0
    do {
        _ = try TextRecognizer.tallText(in: image, cancel: cancel) { _, _ in reads += 1; cancel.cancel() }
        expect(true, false, "cancel stops recognition")
    } catch {
        expect(cancel.isCancelled, true, "cancel stops recognition")
        expect(reads <= TextTiles.atOnce, true, "no further tiles after cancel (\(reads))")
    }
}

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
