//
//  OverlayWindow.swift
//  Borderless panel covering one display. It can become key, so the keyboard
//  works, without activating the app.
//

import AppKit

final class OverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(frame: CGRect, view: NSView) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Panels hide when their app is inactive by default; we never activate.
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        contentView = view
        setFrame(frame, display: false)
    }

    /// Events the capture must not see (while the share menu is open).
    var swallows: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if swallows?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// A click or a key puts the button hint away.
    override func sendEvent(_ event: NSEvent) {
        if swallows?(event) == true { return }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown:
            (contentView as? SelectionView)?.dismissHint()
        default: break
        }
        super.sendEvent(event)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
