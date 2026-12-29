//
//  AnnotationView.swift
//  Shows the marks (and a picked window's own image), redrawing only what
//  changed.
//

import AppKit

/// Draws only; clicks pass through to the selection view.
class PassiveView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class AnnotationView: PassiveView {
    private var marks: [Annotation] = []
    private var clip = CGRect.zero
    /// This display's image: the frozen one, or the picked windows'.
    private var source: FrozenImage?
    /// `source` replaces the frozen screen inside the selection.
    private var windowed = false
    private var transparent = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ new: [Annotation], clip newClip: CGRect, source newSource: FrozenImage,
              windowed newWindowed: Bool, transparent newTransparent: Bool) {
        let replaced = source !== newSource || windowed != newWindowed || transparent != newTransparent
        source = newSource
        windowed = newWindowed
        transparent = newTransparent
        guard replaced || new != marks || newClip != clip else { return }
        var dirty = CGRect.null
        if newClip != clip, windowed || !marks.isEmpty || !new.isEmpty {
            dirty = clip.union(newClip)
        }
        if replaced { dirty = bounds }
        for mark in marks where !new.contains(mark) {
            dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
        }
        for mark in new where !marks.contains(mark) {
            dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
        }
        // A highlight is made from the pixelated areas under and around it.
        if marks.filter({ $0.tool == .pixelate }) != new.filter({ $0.tool == .pixelate }) {
            for mark in new where mark.tool == .highlight {
                dirty = dirty.union(AnnotationGeometry.paintedBounds(mark))
            }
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

    /// Lets go of the picture and of what was drawn.
    func clear() {
        marks = []
        source = nil
        windowed = false
        layer?.contents = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard windowed || !marks.isEmpty,
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: clip)
        if windowed { drawBackground(context, dirtyRect.intersection(clip)) }
        AnnotationRenderer.draw(marks, in: context, area: clip, frozen: source, dirty: dirtyRect,
                                base: windowed)
        context.restoreGState()
    }

    /// What the export will have around the windows: white, or a checkerboard
    /// standing for transparency.
    private func drawBackground(_ context: CGContext, _ area: CGRect) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(area)
        guard transparent, !area.isEmpty else { return }
        let side: CGFloat = 8
        context.setFillColor(CGColor(gray: 0.82, alpha: 1))
        for row in Int(floor(area.minY / side))...Int(floor(area.maxY / side)) {
            for column in Int(floor(area.minX / side))...Int(floor(area.maxX / side))
            where (row + column) % 2 == 0 {
                context.fill(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side,
                                    width: side, height: side))
            }
        }
    }
}
