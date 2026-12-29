//
//  ShareSheet.swift
//  The system's share menu for one file, and the service chosen from it.
//

import AppKit

/// What `ShareSheet` needs of NSSharingServicePicker (replaced in tests).
@MainActor
protocol SharePicker: AnyObject {
    var delegate: NSSharingServicePickerDelegate? { get set }
    func show(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge)
    func close()
}

extension NSSharingServicePicker: SharePicker {}

@MainActor
final class ShareSheet: NSObject, @preconcurrency NSSharingServicePickerDelegate,
                        @preconcurrency NSSharingServiceDelegate {
    static var makePicker: (URL) -> SharePicker = { NSSharingServicePicker(items: [$0]) }
    /// The picker and the service must outlive the view the menu came from.
    private(set) static var live: [ShareSheet] = []

    let file: URL
    /// The menu has gone; true if a service was picked from it.
    var onChoice: ((Bool) -> Void)?
    /// How the picked service ended.
    var onResult: ((ShareResult) -> Void)?

    private(set) var menuOpen = false
    private var picker: SharePicker?
    /// The window the menu was opened from: its button must stay good for as
    /// long as the system may use it, after the capture has gone.
    private var anchorWindow: NSWindow?
    private var service: NSSharingService?

    init(file: URL) {
        self.file = file
        super.init()
    }

    func show(at button: NSView) {
        let picker = Self.makePicker(file)
        picker.delegate = self
        self.picker = picker
        anchorWindow = button.window
        menuOpen = true
        Self.live.append(self)
        picker.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Esc or a click elsewhere: put the menu away without choosing.
    func close() {
        guard menuOpen else { return }
        let picker = self.picker
        dismissed()
        picker?.close()
    }

    private func dismissed() {
        menuOpen = false
        onChoice?(false)
        end()
    }

    private func end() {
        onChoice = nil
        onResult = nil
        // Not at once: the menu may still be calling us or fading out.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated { Self.live.removeAll { $0 === self } }
        }
    }

    // MARK: Picker

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              didChoose service: NSSharingService?) {
        guard menuOpen else { return }
        guard let service else { return dismissed() }
        menuOpen = false
        self.service = service
        // We are a menu bar app: without this the service can open behind.
        NSApp.activate(ignoringOtherApps: true)
        onChoice?(true)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              delegateFor sharingService: NSSharingService) -> NSSharingServiceDelegate? {
        self
    }

    // MARK: Service

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish(.shared)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let error = error as NSError
        let cancelled = error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
        finish(cancelled ? .cancelled : .failed(error.localizedDescription))
    }

    private func finish(_ result: ShareResult) {
        // `end` drops the listener, so it hears of one result only.
        onResult?(result)
        end()
    }
}
