import AppKit
import InterfaceKit

final class MarkdownTextView: NSTextView {
    enum Layout {
        static let horizontalInsetShare: CGFloat = 0.04
        static let horizontalInset: ClosedRange<CGFloat> = 28...72
        static let verticalInset: CGFloat = 24
        static let codeCornerRadius: CGFloat = 8
        static let codeVerticalPadding: CGFloat = 8
        static let quoteBarWidth: CGFloat = 3
        static let quoteBarOffset: CGFloat = 2
        static let ruleThickness: CGFloat = 1
    }

    var codeBackground: NSColor = .quaternaryLabelColor
    var quoteBar: NSColor = .tertiaryLabelColor
    var ruleColor: NSColor = .separatorColor

    var metrics: MarkdownStyle?
    private(set) lazy var selectionHighlight = SelectionHighlight(self)

    override func copy(_ sender: Any?) {
        super.copy(sender)
        if selectedRange().length > 0 { selectionHighlight.blinkCopied() }
    }

    static func horizontalInset(for width: CGFloat) -> CGFloat {
        let wanted = (width * Layout.horizontalInsetShare).rounded()
        return min(max(wanted, Layout.horizontalInset.lowerBound), Layout.horizontalInset.upperBound)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let horizontal = Self.horizontalInset(for: newSize.width)
        guard textContainerInset.width != horizontal else { return }
        textContainerInset = NSSize(width: horizontal, height: Layout.verticalInset)
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(NSPoint(x: newOrigin.x, y: 0))
    }

    struct ReadingPosition {
        let character: Int
        let offset: CGFloat
    }

    var readingPosition: ReadingPosition? {
        guard let layoutManager, let textContainer, let length = textStorage?.length, length > 0,
            let top = enclosingScrollView?.contentView.bounds.minY, top > 0
        else { return nil }
        let point = NSPoint(x: 0, y: top - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return ReadingPosition(
            character: layoutManager.characterIndexForGlyph(at: glyph), offset: point.y - line.minY)
    }

    func restore(_ position: ReadingPosition?) {
        guard let layoutManager, let position, let length = textStorage?.length, length > 0 else {
            scroll(.zero)
            return
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(position.character, length - 1))
        layoutManager.ensureLayout(forGlyphRange: NSRange(location: 0, length: glyph + 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        scroll(NSPoint(x: 0, y: max(0, line.minY + position.offset + textContainerOrigin.y)))
    }

    var onToggleTask: ((_ ordinal: Int, _ total: Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if let task = task(at: convert(event.locationInWindow, from: nil)) {
            onToggleTask?(task.ordinal, task.total)
            return
        }
        super.mouseDown(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let storage = textStorage, let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let visible = layoutManager.characterRange(
            forGlyphRange: layoutManager.glyphRange(
                forBoundingRect: visibleRect.offsetBy(dx: -origin.x, dy: -origin.y), in: textContainer),
            actualGlyphRange: nil)
        storage.enumerateAttribute(.markdownTask, in: visible) { value, range, _ in
            guard value != nil else { return }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            addCursorRect(rect.offsetBy(dx: origin.x, dy: origin.y), cursor: .pointingHand)
        }
    }

    private func task(at point: NSPoint) -> (ordinal: Int, total: Int)? {
        guard let storage = textStorage, let layoutManager, let textContainer, storage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let location = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: location, in: textContainer)
        guard
            layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
                .contains(location)
        else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < storage.length, storage.attribute(.markdownTask, at: index, effectiveRange: nil) != nil else {
            return nil
        }
        var ordinal = 0
        var total = 0
        storage.enumerateAttribute(.markdownTask, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil else { return }
            if range.upperBound <= index { ordinal += 1 }
            total += 1
        }
        return (ordinal, total)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if FindKeyEquivalent.handle(event, in: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let container = textContainer, let storage = textStorage else { return }
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: container)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let origin = textContainerOrigin
        let contentWidth = container.size.width
        let searchRange = expanded(characters, in: storage, key: .markdownCodeBlock)
        storage.enumerateAttribute(.markdownCodeBlock, in: searchRange) { value, range, _ in
            guard value != nil, let used = usedRect(for: range) else { return }
            let indent =
                (storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?
                .headIndent ?? 0
            let left = origin.x + max(0, indent - (metrics?.codePadding ?? 0))
            let box = NSRect(
                x: left, y: used.minY + origin.y - Layout.codeVerticalPadding,
                width: origin.x + contentWidth - left,
                height: used.height + Layout.codeVerticalPadding * 2)
            codeBackground.setFill()
            NSBezierPath(roundedRect: box, xRadius: Layout.codeCornerRadius, yRadius: Layout.codeCornerRadius).fill()
        }
        quoteBar.setFill()
        for (range, level) in quoteSpans(in: expanded(characters, in: storage, key: .markdownQuote), of: storage) {
            guard let used = usedRect(for: range) else { continue }
            let x = origin.x + CGFloat(level) * (metrics?.quoteIndent ?? 0) + Layout.quoteBarOffset
            NSRect(x: x, y: used.minY + origin.y, width: Layout.quoteBarWidth, height: used.height).fill()
        }
        storage.enumerateAttribute(.markdownRule, in: characters) { value, range, _ in
            guard value != nil, let used = usedRect(for: range) else { return }
            ruleColor.setFill()
            NSRect(x: origin.x, y: used.midY + origin.y, width: contentWidth, height: Layout.ruleThickness).fill()
        }
    }

    private func quoteSpans(in range: NSRange, of storage: NSTextStorage) -> [(NSRange, Int)] {
        var spans: [(NSRange, Int)] = []
        var open: [Int: Int] = [:]
        var end = range.location
        storage.enumerateAttribute(.markdownQuote, in: range) { value, run, _ in
            let depth = value as? Int ?? 0
            for level in open.keys.sorted() where level >= depth {
                if let start = open.removeValue(forKey: level) {
                    spans.append((NSRange(location: start, length: run.location - start), level))
                }
            }
            for level in 0..<depth where open[level] == nil {
                open[level] = run.location
            }
            end = NSMaxRange(run)
        }
        for (level, start) in open {
            spans.append((NSRange(location: start, length: end - start), level))
        }
        return spans
    }

    private func expanded(_ range: NSRange, in storage: NSTextStorage, key: NSAttributedString.Key) -> NSRange {
        guard storage.length > 0 else { return range }
        var start = range.location
        var end = NSMaxRange(range)
        var effective = NSRange()
        if start < storage.length,
            storage.attribute(
                key, at: start, longestEffectiveRange: &effective, in: NSRange(location: 0, length: storage.length))
                != nil
        {
            start = effective.location
        }
        if end > 0, end <= storage.length,
            storage.attribute(
                key, at: end - 1, longestEffectiveRange: &effective, in: NSRange(location: 0, length: storage.length))
                != nil
        {
            end = NSMaxRange(effective)
        }
        return NSRange(location: start, length: end - start)
    }

    private func usedRect(for range: NSRange) -> NSRect? {
        guard let layoutManager, range.length > 0 else { return nil }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var union: NSRect?
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            union = union.map { $0.union(used) } ?? used
        }
        return union
    }
}
