import AppKit

final class CodeTextView: NSTextView {
    struct LineMark {
        let range: NSRange
        let color: NSColor
    }

    var currentLineColor: NSColor = .clear
    var showsCurrentLine = true
    var markedLine: LineMark? {
        didSet { needsDisplay = true }
    }
    var flash: LineMark? {
        didSet { needsDisplay = true }
    }
    private var lastCaretRect: NSRect?

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if let markedLine, let lineRect = lineRect(for: markedLine.range), lineRect.intersects(rect) {
            markedLine.color.setFill()
            lineRect.fill()
        }
        if showsCurrentLine, selectedRange().length == 0, let caretRect = currentLineRect(), caretRect.intersects(rect)
        {
            currentLineColor.setFill()
            caretRect.fill()
        }
        if let flash, let lineRect = lineRect(for: flash.range), lineRect.intersects(rect) {
            flash.color.setFill()
            lineRect.fill()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if FindKeyEquivalent.handle(event, in: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    func refreshCurrentLine() {
        let newRect = currentLineRect()
        if let lastCaretRect { setNeedsDisplay(lastCaretRect) }
        if let newRect { setNeedsDisplay(newRect) }
        lastCaretRect = newRect
    }

    func currentLineRect() -> NSRect? {
        lineRect(for: NSRange(location: selectedRange().location, length: 0))
    }

    func lineRect(for range: NSRange) -> NSRect? {
        guard let layoutManager, let storage = textStorage else { return nil }
        let length = storage.length
        var fragment: NSRect
        if range.location >= length {
            fragment = layoutManager.extraLineFragmentRect
            if fragment.isEmpty {
                guard length > 0 else { return nil }
                let glyph = layoutManager.glyphIndexForCharacter(at: length - 1)
                fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
            fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        return NSRect(x: 0, y: fragment.minY + textContainerOrigin.y, width: bounds.width, height: fragment.height)
    }
}
