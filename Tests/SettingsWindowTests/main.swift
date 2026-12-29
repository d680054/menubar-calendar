// The app's own windows: Settings, opened the way the menu and the calendar's
// button open it, and the tooltip over a date.

import AppKit

var checks = 0, failures = 0
func expect<T: Equatable>(_ got: T, _ want: T, _ what: String, line: Int = #line) {
    checks += 1
    if got != want {
        failures += 1
        print("FAIL line \(line): \(what): got \(got), expected \(want)")
    }
}

@MainActor
func run() {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    func open() { delegate.perform(NSSelectorFromString("handleOpenSettingsWindow:"), with: nil) }
    func windows() -> [NSWindow] { NSApp.windows.filter { $0.identifier?.rawValue == "settings" && $0.isVisible } }
    func spin(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func content(_ window: NSWindow) -> NSSize { window.contentViewController!.view.frame.size }

    open()
    expect(windows().count, 1, "a window is shown")
    guard let window = windows().first else { return }
    // Not to be seen while the tests run.
    window.alphaValue = 0
    let full = NSSize(width: 480, height: 560)
    // Before any run loop turn: nothing may depend on a later resize.
    expect(content(window), full, "full size at once")
    expect(window.frame.width, 480, "frame width")
    let screen = NSScreen.main!.visibleFrame
    expect(screen.contains(window.frame), true, "on the visible screen at once (\(window.frame) in \(screen))")
    spin(1)
    expect(content(window), full, "and stays full size")
    expect(screen.contains(window.frame), true, "and stays on screen (\(window.frame))")
    expect(window.canBecomeKey, true, "can take typing")
    expect(window.level, .normal, "an ordinary window")

    open()
    expect(windows().count, 1, "a second request opens no second window")
    expect(windows().first === window, true, "it is the same one")

    window.close()
    expect(windows().count, 0, "closed")
    open()
    expect(windows().count, 1, "opens again")
    if let again = windows().first {
        again.alphaValue = 0
        expect(content(again), full, "full size again")
        expect(again === window, false, "as a new window")
        again.close()
    }

    // Placement on screens: dead centre, else kept clear of the menu bar and Dock.
    let size = NSSize(width: 480, height: 612)
    func at(_ screen: NSRect, _ visible: NSRect) -> NSRect {
        NSRect(origin: AppDelegate.centeredOrigin(size, screen: screen, visible: visible), size: size)
    }
    let big = NSRect(x: 0, y: 0, width: 1512, height: 982)
    expect(at(big, NSRect(x: 0, y: 70, width: 1512, height: 880)).origin, NSPoint(x: 516, y: 185), "centre")
    let second = NSRect(x: -1920, y: 200, width: 1920, height: 1080)
    expect(second.contains(at(second, second)), true, "a screen left of the main one")
    let low = NSRect(x: 0, y: 0, width: 1280, height: 720), room = NSRect(x: 0, y: 80, width: 1280, height: 615)
    expect(room.contains(at(low, room)), true, "a low screen with a Dock")
    let tiny = NSRect(x: 0, y: 0, width: 1024, height: 600), small = NSRect(x: 0, y: 0, width: 1024, height: 575)
    expect(at(tiny, small).maxY, 575, "too tall: the title bar stays on screen")
}

/// The columns with ink in each line of text of a rendered label.
func ink(_ rep: NSBitmapImageRep) -> [(left: Int, right: Int)] {
    var lines: [(left: Int, right: Int)] = []
    var inLine = false
    for y in 0..<rep.pixelsHigh {
        let columns = (0..<rep.pixelsWide).filter { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.3 }
        guard let left = columns.first, let right = columns.last else { inLine = false; continue }
        if inLine {
            let last = lines.count - 1
            lines[last] = (min(lines[last].left, left), max(lines[last].right, right))
        } else {
            lines.append((left, right))
            inLine = true
        }
    }
    return lines
}

@MainActor
func tooltips() {
    let tips = TooltipController.shared
    let screen = NSScreen.main!.visibleFrame
    let middle = NSPoint(x: screen.midX, y: screen.midY)
    for (name, text) in [
        ("two events", "Boxing Day\nVIC Summer Holidays (2026–27)"),
        ("a long line", "Boxing Day\nVictorian school summer holidays, the longest break of the whole year, ending late January"),
        ("Chinese", "元旦\n维多利亚州中小学暑期长假（二〇二六至二〇二七学年），一直放到一月底，请提前安排好孩子的活动与出行计划"),
        ("one long word", "A\n" + String(repeating: "W", count: 90))
    ] {
        tips.show(text, anchor: middle)
        let panel = tips.panel!
        panel.alphaValue = 0
        let label = panel.contentView!.subviews.compactMap { $0 as? TooltipLabelView }.first!
        let rep = label.bitmapImageRepForCachingDisplay(in: label.bounds)!
        label.cacheDisplay(in: label.bounds, to: rep)
        let lines = ink(rep)
        let scale = CGFloat(rep.pixelsWide) / label.bounds.width
        expect(lines.count >= text.components(separatedBy: "\n").count, true, "\(name): every line drawn")
        let lefts = lines.map { CGFloat($0.left) / scale }
        expect(lefts.max()! - lefts.min()! <= 2.5, true, "\(name): one left edge (\(lefts))")
        expect(lines.allSatisfy { $0.right < rep.pixelsWide - 1 }, true, "\(name): nothing cut at the right")
        // The whole text fits the label's height.
        let needed = label.attributed.boundingRect(with: NSSize(width: label.bounds.width, height: 4000),
                                                   options: [.usesLineFragmentOrigin, .usesFontLeading])
        expect(needed.height <= label.bounds.height + 0.5, true, "\(name): nothing cut at the bottom")
        let right = panel.frame.width - label.frame.maxX
        expect(abs(right - label.frame.minX) < 0.5, true, "\(name): even sides")
        let used = CGFloat(lines.map(\.right).max()!) / scale
        expect(label.bounds.width - used < 24, true, "\(name): no wide gap on the right (\(label.bounds.width - used))")
        for x in [screen.minX + 1, screen.maxX - 1] {
            for y in [screen.minY + 1, screen.maxY - 1] {
                tips.show(text, anchor: NSPoint(x: x, y: y))
                tips.panel!.alphaValue = 0
                expect(screen.contains(tips.panel!.frame), true, "\(name): on screen at \(x), \(y)")
            }
        }
        tips.hide()
    }
}

MainActor.assumeIsolated { run(); tooltips() }
print("\(checks) settings window checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
