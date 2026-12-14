import AppKit
import TerminalCore

final class LineNumberRuler: NSRulerView {
    enum Layout {
        static let padding: CGFloat = 10
        static let minimumDigits = 3
        static let fontScale: CGFloat = 0.85
    }

    weak var textView: CodeTextView?
    var lineStarts: () -> LineStarts = { LineStarts() }
    private var numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private var numberColor = NSColor.secondaryLabelColor
    private var currentNumberColor = NSColor.labelColor
    private var fillColor = NSColor.textBackgroundColor
    private var digits = 0
    private var dragAnchorLine: Int?

    init(textView: CodeTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    func apply(theme: ViewerTheme) {
        numberFont = .monospacedDigitSystemFont(ofSize: theme.font.pointSize * Layout.fontScale, weight: .regular)
        numberColor = theme.muted.withAlphaComponent(0.7)
        currentNumberColor = theme.foreground
        fillColor = theme.background
        digits = 0
        updateThickness(lineCount: lineStarts().count)
        needsDisplay = true
    }

    func updateThickness(lineCount: Int) {
        let needed = max(Layout.minimumDigits, String(lineCount).count)
        guard needed != digits else { return }
        digits = needed
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: numberFont]).width
        ruleThickness = ceil(digitWidth * CGFloat(needed) + Layout.padding * 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        let area = dirtyRect.intersection(bounds)
        fillColor.setFill()
        area.fill()
        drawHashMarksAndLabels(in: area)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer
        else { return }
        let starts = lineStarts()
        let visible = textView.visibleRect
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visible, in: container)
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let caretLine = starts.line(containing: textView.selectedRange().location)
        let offsetY = convert(NSPoint.zero, from: textView).y + textView.textContainerOrigin.y
        var line = starts.line(containing: characterRange.location)
        let lineHeight = numberFont.ascender - numberFont.descender
        while line < starts.count {
            let start = starts.starts[line]
            let fragment: NSRect
            if start >= starts.length {
                fragment = layoutManager.extraLineFragmentRect
                if fragment.isEmpty && starts.length > 0 { break }
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: start)
                fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let top = fragment.minY + offsetY
            if top > bounds.maxY { break }
            if fragment.maxY + offsetY >= rect.minY {
                let label = String(line + 1) as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: numberFont, .foregroundColor: line == caretLine ? currentNumberColor : numberColor,
                ]
                let width = label.size(withAttributes: attributes).width
                let point = NSPoint(
                    x: ruleThickness - Layout.padding - width, y: top + (fragment.height - lineHeight) / 2)
                label.draw(at: point, withAttributes: attributes)
            }
            line += 1
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let textView, let line = line(at: event) else { return }
        textView.window?.makeFirstResponder(textView)
        let starts = lineStarts()
        if event.modifierFlags.contains(.shift) {
            let selection = textView.selectedRange()
            let first = starts.line(containing: selection.location)
            let last = starts.line(containing: max(selection.location, NSMaxRange(selection) - 1))
            dragAnchorLine = line < first ? last : first
        } else {
            dragAnchorLine = line
        }
        selectLines(from: dragAnchorLine ?? line, to: line)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let textView, let anchor = dragAnchorLine, let line = line(at: event) else { return }
        selectLines(from: anchor, to: line)
        textView.autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        dragAnchorLine = nil
    }

    func selectLines(from anchor: Int, to line: Int) {
        guard let textView else { return }
        let starts = lineStarts()
        let first = max(0, min(anchor, line))
        let last = min(max(anchor, line), starts.count - 1)
        guard first < starts.count else { return }
        let start = starts.starts[first]
        let end = last + 1 < starts.count ? starts.starts[last + 1] : starts.length
        textView.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
    }

    private func line(at event: NSEvent) -> Int? {
        guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer
        else { return nil }
        let point = textView.convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(x: 0, y: point.y - textView.textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: container)
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        return lineStarts().line(containing: character)
    }
}
