//
//  MarkTextView.swift
//  Inline editor for a text mark, in the mark's own font, colour and place.
//

import AppKit

final class MarkTextView: NSTextView, NSTextViewDelegate {
    var onFinish: (() -> Void)?

    private var topLeft = CGPoint.zero
    private var style = MarkStyle(color: .red, size: 20)
    private let history = UndoManager()

    convenience init(topLeft: CGPoint, string: String, style: MarkStyle) {
        // TextKit 1, matching AnnotationRenderer's layout.
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 100_000, height: 100_000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        self.init(frame: .zero, textContainer: container)
        self.topLeft = topLeft
        drawsBackground = false
        textContainerInset = .zero
        isRichText = false
        allowsUndo = true
        isHorizontallyResizable = false
        isVerticallyResizable = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isContinuousSpellCheckingEnabled = false
        delegate = self
        self.string = string
        apply(style, force: true)
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
    }

    func apply(_ new: MarkStyle, force: Bool = false) {
        guard force || new != style else { return }
        style = new
        let attributes = AnnotationRenderer.textAttributes(new)
        typingAttributes = attributes
        insertionPointColor = NSColor(cgColor: new.color.cgColor) ?? .red
        // Input-method composition keeps its own attributes until confirmed.
        if !hasMarkedText() {
            textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: (string as NSString).length))
        }
        fit()
    }

    /// Grows with the text while the top-left corner stays put.
    private func fit() {
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let line = layoutManager.defaultLineHeight(for: AnnotationRenderer.font(size: style.size))
        let height = ceil(max(used.height, layoutManager.extraLineFragmentRect.maxY, line))
        let width = ceil(max(used.width, style.size)) + 4   // room for the caret
        frame = CGRect(x: topLeft.x, y: topLeft.y - height, width: width, height: height)
        needsDisplay = true
    }

    func textDidChange(_ notification: Notification) { fit() }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        fit()
    }

    func undoManager(for view: NSTextView) -> UndoManager? { history }

    /// Esc finishes. An input method that is composing consumes Esc, Return
    /// and Space itself, so they never get here then.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)), !hasMarkedText() else { return false }
        onFinish?()
        return true
    }

    func handleCommand(key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
        if key == "z", modifiers == [.command, .shift] { history.redo(); fit(); return true }
        guard modifiers == .command else { return false }
        switch key {
        case "c": copy(nil)
        case "v": pasteAsPlainText(nil)
        case "x": cut(nil)
        case "a": selectAll(nil)
        case "z": history.undo(); fit()
        default: return false
        }
        return true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // A context menu would open behind the overlay; right-click finishes.
    override func rightMouseDown(with event: NSEvent) { onFinish?() }
}
