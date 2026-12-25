import AppKit
import InterfaceKit
import TerminalCore

final class CodeTextView: NSTextView {
    struct LineMark {
        let range: NSRange
        let color: NSColor
    }

    enum Layout {
        static let caretWidth: CGFloat = 2
        static let wholeLineLimit = 20_000
    }

    var currentLineColor: NSColor = .clear
    var showsCurrentLine = true
    var markedLine: LineMark? {
        didSet { needsDisplay = true }
    }
    var flash: LineMark? {
        didSet { needsDisplay = true }
    }
    var onToggleWrap: (() -> Void)?
    var onGoToLine: (() -> Void)?
    var indentStyle = IndentStyle.spaces(IndentStyle.fallbackWidth)
    var lineCommentPrefix: String?
    var pairsQuotes = false
    var pendingClosers = 0
    var isTypingPair = false
    private var lastCaretRect: NSRect?
    var cursors: [TextCursor] = []
    var primaryIndex = 0
    var isApplyingCursors = false

    private(set) lazy var selectionHighlight = SelectionHighlight(self)

    var hasMultipleCursors: Bool { cursors.count > 1 }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if let markedLine, let lineRect = lineRect(for: markedLine.range), lineRect.intersects(rect) {
            markedLine.color.setFill()
            lineRect.fill()
        }
        if showsCurrentLine, !hasMultipleCursors, selectedRange().length == 0, let caretRect = currentLineRect(),
            caretRect.intersects(rect)
        {
            currentLineColor.setFill()
            caretRect.fill()
        }
        if let flash, let lineRect = lineRect(for: flash.range), lineRect.intersects(rect) {
            flash.color.setFill()
            lineRect.fill()
        }
        drawExtraSelections(in: rect)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawExtraCarets(in: dirtyRect)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if FindKeyEquivalent.handle(event, in: self) { return true }
        if handleEditingKeyEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.shortcutModifiers
        if flags == .option, event.keyCode == KeyCode.z, let onToggleWrap {
            onToggleWrap()
            return
        }
        if isEditable, !hasMarkedText(), event.keyCode == KeyCode.up || event.keyCode == KeyCode.down {
            let down = event.keyCode == KeyCode.down
            if flags == .option {
                moveLines(down: down)
                return
            }
            if flags == [.option, .shift] {
                duplicateLines(keepingCursor: !down)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        if isEditable, !hasMarkedText(), performLineCommand(selector) { return }
        if hasMultipleCursors {
            if performMultiCursorCommand(selector) { return }
            collapseCursors()
        }
        super.doCommand(by: selector)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        if hasMultipleCursors {
            applyMultiCursor(MultiCursor.insert(text, at: cursors))
            return
        }
        if isEditable, !hasMarkedText(), replacementRange.location == NSNotFound,
            let paired = LineEditing.pairing(
                typing: text, at: TextCursor(selecting: selectedRange()), pendingClosers: pendingClosers,
                pairsQuotes: pairsQuotes, in: self.string as NSString)
        {
            typingPair { applyMultiCursor(paired.result) }
            pendingClosers = paired.pendingClosers
            return
        }
        typingPair { super.insertText(string, replacementRange: replacementRange) }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard !hasMultipleCursors else { return }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool
    ) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !isTypingPair { pendingClosers = 0 }
        guard !isApplyingCursors, !stillSelectingFlag else { return }
        let selected = selectedRanges.map(\.rangeValue)
        if selected.count > 1 {
            cursors = MultiCursor.normalized(selected.map { TextCursor(selecting: $0) })
            primaryIndex = cursors.count - 1
            needsDisplay = true
        } else if !cursors.isEmpty {
            cursors = []
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let flags = event.shortcutModifiers
        guard flags == .option, isEditable, event.clickCount == 1 else {
            super.mouseDown(with: event)
            return
        }
        window?.makeFirstResponder(self)
        toggleCursor(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)))
    }

    override func copy(_ sender: Any?) {
        guard hasMultipleCursors else {
            super.copy(sender)
            if selectedRange().length > 0 { selectionHighlight.blinkCopied() }
            return
        }
        if copySelections() { selectionHighlight.blinkCopied() }
    }

    override func cut(_ sender: Any?) {
        guard hasMultipleCursors else { return super.cut(sender) }
        guard copySelections() else { return }
        applyMultiCursor(MultiCursor.replace(cursors, with: Array(repeating: "", count: cursors.count)))
    }

    override func paste(_ sender: Any?) {
        guard hasMultipleCursors else { return super.paste(sender) }
        pasteIntoCursors()
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard hasMultipleCursors else { return super.pasteAsPlainText(sender) }
        pasteIntoCursors()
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
        var location = range.location
        if location >= length {
            let extra = layoutManager.extraLineFragmentRect
            if !extra.isEmpty {
                return NSRect(x: 0, y: extra.minY + textContainerOrigin.y, width: bounds.width, height: extra.height)
            }
            guard length > 0 else { return nil }
            location = length - 1
        }
        let paragraph = (storage.string as NSString).lineRange(for: NSRange(location: location, length: 0))
        guard paragraph.length <= Layout.wholeLineLimit else {
            let glyph = layoutManager.glyphIndexForCharacter(at: location)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            return NSRect(
                x: 0, y: fragment.minY + textContainerOrigin.y, width: bounds.width, height: fragment.height)
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        let first = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let last = layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
        let fragment = first.union(last)
        return NSRect(x: 0, y: fragment.minY + textContainerOrigin.y, width: bounds.width, height: fragment.height)
    }
}
