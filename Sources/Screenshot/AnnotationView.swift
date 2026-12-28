//
//  AnnotationView.swift
//  Shows the marks, redrawing only what changed.
//

import AppKit

/// Draws only; clicks pass through to the selection view.
class PassiveView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class AnnotationView: PassiveView {
    private var marks: [Annotation] = []
    private var clip = CGRect.zero
    /// This display's captured image, for pixelated areas.
    var frozen: FrozenImage?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ new: [Annotation], clip newClip: CGRect) {
        guard new != marks || newClip != clip else { return }
        var dirty = CGRect.null
        if newClip != clip, !marks.isEmpty || !new.isEmpty {
            dirty = clip.union(newClip)
        }
        for mark in marks where !new.contains(mark) {
            dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
        }
        for mark in new where !marks.contains(mark) {
            dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
        }
        // Darkening covers the whole selection.
        if marks.filter({ $0.tool == .highlight }) != new.filter({ $0.tool == .highlight }) {
            dirty = dirty.union(newClip)
        }
        // Removing a marker renumbers the ones after it.
        let before = AnnotationGeometry.numbers(marks), after = AnnotationGeometry.numbers(new)
        for mark in new where before[mark.id] != after[mark.id] {
            dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
        }
        // Same marks in a new order.
        if dirty.isNull, new != marks { dirty = bounds }
        marks = new
        clip = newClip
        if !dirty.isNull { setNeedsDisplay(dirty.insetBy(dx: -2, dy: -2).integral) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !marks.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: clip)
        AnnotationRenderer.draw(marks, in: context, area: clip, frozen: frozen, dirty: dirtyRect)
        context.restoreGState()
    }
}
