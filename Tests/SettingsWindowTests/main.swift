// Settings, opened the way the menu and the calendar's button open it.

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

MainActor.assumeIsolated { run() }
print("\(checks) settings window checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
