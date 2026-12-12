import AppKit

final class MarkdownTextView: NSTextView {
    enum Layout {
        static let maximumTextWidth: CGFloat = 820
        static let minimumHorizontalInset: CGFloat = 28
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

    override func setFrameSize(_ newSize: NSSize) {
        let horizontal = max(Layout.minimumHorizontalInset, (newSize.width - Layout.maximumTextWidth) / 2)
        if textContainerInset.width != horizontal {
            textContainerInset = NSSize(width: horizontal, height: Layout.verticalInset)
        }
        super.setFrameSize(newSize)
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
            let left = origin.x + max(0, indent - MarkdownStyle.codePadding)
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
            let x = origin.x + CGFloat(level) * MarkdownStyle.quoteIndent + Layout.quoteBarOffset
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
