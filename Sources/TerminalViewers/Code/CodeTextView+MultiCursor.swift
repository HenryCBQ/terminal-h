import AppKit
import TerminalCore

extension CodeTextView {
    private static let motions: [String: (CursorMotion, Bool)] = [
        "moveLeft:": (.left, false), "moveBackward:": (.left, false),
        "moveRight:": (.right, false), "moveForward:": (.right, false),
        "moveUp:": (.up, false), "moveDown:": (.down, false),
        "moveWordLeft:": (.wordLeft, false), "moveWordBackward:": (.wordLeft, false),
        "moveWordRight:": (.wordRight, false), "moveWordForward:": (.wordRight, false),
        "moveToBeginningOfLine:": (.lineStart, false), "moveToLeftEndOfLine:": (.lineStart, false),
        "moveToBeginningOfParagraph:": (.lineStart, false),
        "moveToEndOfLine:": (.lineEnd, false), "moveToRightEndOfLine:": (.lineEnd, false),
        "moveToEndOfParagraph:": (.lineEnd, false),
        "moveLeftAndModifySelection:": (.left, true), "moveBackwardAndModifySelection:": (.left, true),
        "moveRightAndModifySelection:": (.right, true), "moveForwardAndModifySelection:": (.right, true),
        "moveUpAndModifySelection:": (.up, true), "moveDownAndModifySelection:": (.down, true),
        "moveWordLeftAndModifySelection:": (.wordLeft, true), "moveWordBackwardAndModifySelection:": (.wordLeft, true),
        "moveWordRightAndModifySelection:": (.wordRight, true),
        "moveWordForwardAndModifySelection:": (.wordRight, true),
        "moveToBeginningOfLineAndModifySelection:": (.lineStart, true),
        "moveToLeftEndOfLineAndModifySelection:": (.lineStart, true),
        "moveToBeginningOfParagraphAndModifySelection:": (.lineStart, true),
        "moveToEndOfLineAndModifySelection:": (.lineEnd, true),
        "moveToRightEndOfLineAndModifySelection:": (.lineEnd, true),
        "moveToEndOfParagraphAndModifySelection:": (.lineEnd, true),
    ]

    private static let upArrow = Unicode.Scalar(UInt32(NSUpArrowFunctionKey)) ?? " "
    private static let downArrow = Unicode.Scalar(UInt32(NSDownArrowFunctionKey)) ?? " "

    private static let insertions: [String: String] = [
        "insertNewline:": "\n", "insertNewlineIgnoringFieldEditor:": "\n", "insertLineBreak:": "\n",
        "insertTab:": "\t", "insertTabIgnoringFieldEditor:": "\t",
    ]

    var activeCursors: [TextCursor] {
        hasMultipleCursors ? cursors : [TextCursor(selecting: selectedRange())]
    }

    private var primaryCursor: TextCursor {
        let current = activeCursors
        return current[min(primaryIndex, current.count - 1)]
    }

    func performMultiCursorCommand(_ selector: Selector) -> Bool {
        let name = NSStringFromSelector(selector)
        let text = string as NSString
        if let (motion, extending) = Self.motions[name] {
            let primaryHead = MultiCursor.target(of: primaryCursor.head, motion, in: text)
            let moved = MultiCursor.move(cursors, motion, extending: extending, in: text)
            setCursors(moved, primaryNear: primaryHead)
            return true
        }
        if let insertion = Self.insertions[name] {
            guard isEditable else { return true }
            applyMultiCursor(MultiCursor.insert(insertion, at: cursors))
            return true
        }
        guard isEditable || name == "cancelOperation:" else { return false }
        switch name {
        case "deleteBackward:", "deleteBackwardByDecomposingPreviousCharacter:":
            applyMultiCursor(MultiCursor.deleteBackward(cursors, in: text))
        case "deleteForward:":
            applyMultiCursor(MultiCursor.deleteForward(cursors, in: text))
        case "deleteWordBackward:":
            applyMultiCursor(MultiCursor.deleteBackward(cursors, in: text, byWord: true))
        case "deleteWordForward:":
            applyMultiCursor(MultiCursor.deleteForward(cursors, in: text, byWord: true))
        case "deleteToBeginningOfLine:", "deleteToBeginningOfParagraph:":
            applyMultiCursor(MultiCursor.deleteToLineStart(cursors, in: text))
        case "cancelOperation:":
            collapseCursors()
        default:
            return false
        }
        return true
    }

    func typingPair(_ body: () -> Void) {
        let wasTyping = isTypingPair
        isTypingPair = true
        body()
        isTypingPair = wasTyping
    }

    func performLineCommand(_ selector: Selector) -> Bool {
        let text = string as NSString
        switch NSStringFromSelector(selector) {
        case "insertTab:":
            applyMultiCursor(LineEditing.tab(activeCursors, style: indentStyle, in: text))
        case "insertBacktab:":
            applyMultiCursor(LineEditing.outdent(activeCursors, style: indentStyle, in: text))
        case "insertNewline:":
            applyMultiCursor(LineEditing.newline(activeCursors, style: indentStyle, in: text))
        case "deleteBackward:":
            guard !hasMultipleCursors,
                let result = LineEditing.pairDeletion(
                    at: TextCursor(selecting: selectedRange()), pendingClosers: pendingClosers, in: text)
            else { return false }
            let remaining = pendingClosers - 1
            typingPair { applyMultiCursor(result) }
            pendingClosers = remaining
        default:
            return false
        }
        return true
    }

    func moveLines(down: Bool) {
        guard let result = LineEditing.moveLines(activeCursors, down: down, in: string as NSString) else {
            NSSound.beep()
            return
        }
        applyMultiCursor(result)
    }

    func duplicateLines(keepingCursor: Bool) {
        applyMultiCursor(
            LineEditing.duplicateLines(activeCursors, movingCursors: !keepingCursor, in: string as NSString))
    }

    func toggleComment() {
        guard let lineCommentPrefix else {
            NSSound.beep()
            return
        }
        applyMultiCursor(LineEditing.toggleComment(activeCursors, prefix: lineCommentPrefix, in: string as NSString))
    }

    func handleEditingKeyEquivalent(_ event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard let key = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first else { return false }
        if flags == .control, key == "g", let onGoToLine {
            onGoToLine()
            return true
        }
        guard isEditable else { return false }
        switch (flags, key) {
        case (.command, "/"), ([.command, .shift], "/"): toggleComment()
        case (.command, "d"): selectNextOccurrence()
        case ([.command, .shift], "l"): selectAllOccurrences()
        case ([.command, .shift], "k"): deleteLines()
        case (.command, "l"): selectLines()
        case ([.command, .option], Self.upArrow): addCursorVertically(down: false)
        case ([.command, .option], Self.downArrow): addCursorVertically(down: true)
        default: return false
        }
        return true
    }

    func setCursors(_ newCursors: [TextCursor], primaryNear location: Int? = nil) {
        let normalized = MultiCursor.normalized(newCursors)
        guard !normalized.isEmpty else { return }
        let primary =
            location.flatMap { target in
                normalized.firstIndex { NSLocationInRange(target, $0.range) || $0.head == target }
            } ?? normalized.count - 1
        isApplyingCursors = true
        defer { isApplyingCursors = false }
        let chosen = normalized[primary]
        if normalized.count == 1 {
            cursors = []
            primaryIndex = 0
        } else {
            cursors = normalized
            primaryIndex = primary
        }
        setSelectedRange(chosen.range)
        scrollRangeToVisible(NSRange(location: chosen.head, length: 0))
        needsDisplay = true
    }

    func collapseCursors() {
        guard hasMultipleCursors else { return }
        let primary = primaryCursor
        setCursors([primary])
    }

    func applyMultiCursor(_ result: MultiCursorResult) {
        guard let storage = textStorage else { return }
        let edits = result.edits.filter { $0.range.length > 0 || !$0.replacement.isEmpty }
        guard !edits.isEmpty else {
            setCursors(result.cursors, primaryNear: result.cursors[min(primaryIndex, result.cursors.count - 1)].head)
            return
        }
        let ranges = edits.map { NSValue(range: $0.range) }
        guard shouldChangeText(inRanges: ranges, replacementStrings: edits.map(\.replacement)) else { return }
        let attributes = typingAttributes
        let primary = min(primaryIndex, result.cursors.count - 1)
        storage.beginEditing()
        for edit in edits.reversed() {
            storage.replaceCharacters(
                in: edit.range, with: NSAttributedString(string: edit.replacement, attributes: attributes))
        }
        storage.endEditing()
        didChangeText()
        setCursors(result.cursors, primaryNear: result.cursors[primary].head)
    }

    func toggleCursor(at location: Int) {
        var current = activeCursors
        if current.count > 1, let existing = current.firstIndex(where: { $0.isEmpty && $0.head == location }) {
            current.remove(at: existing)
            setCursors(current, primaryNear: current.last?.head)
            return
        }
        current.append(TextCursor(at: location))
        setCursors(current, primaryNear: location)
    }

    func selectNextOccurrence() {
        let text = string as NSString
        let current = activeCursors
        let primary = primaryCursor
        if primary.isEmpty {
            guard let word = MultiCursor.wordRange(at: primary.head, in: text) else {
                NSSound.beep()
                return
            }
            var replaced = current
            replaced[min(primaryIndex, replaced.count - 1)] = TextCursor(selecting: word)
            setCursors(replaced, primaryNear: word.location)
            return
        }
        let needle = text.substring(with: primary.range)
        guard
            let next = MultiCursor.nextOccurrence(
                of: needle, after: NSMaxRange(primary.range), in: text, skipping: current.map(\.range))
        else {
            NSSound.beep()
            return
        }
        setCursors(current + [TextCursor(selecting: next)], primaryNear: next.location)
    }

    func selectAllOccurrences() {
        let text = string as NSString
        let primary = primaryCursor
        guard let range = primary.isEmpty ? MultiCursor.wordRange(at: primary.head, in: text) : primary.range else {
            NSSound.beep()
            return
        }
        let all = MultiCursor.occurrences(of: text.substring(with: range), in: text)
        setCursors(all.map { TextCursor(selecting: $0) }, primaryNear: range.location)
    }

    func addCursorVertically(down: Bool) {
        let text = string as NSString
        let current = activeCursors
        let added = MultiCursor.addingVertical(current, down: down, in: text)
        guard added.count > current.count else {
            NSSound.beep()
            return
        }
        let edge = down ? added.map(\.head).max() : added.map(\.head).min()
        setCursors(added, primaryNear: edge)
    }

    func deleteLines() {
        applyMultiCursor(MultiCursor.lineEdits(deletingLinesOf: activeCursors, in: string as NSString))
    }

    func selectLines() {
        let text = string as NSString
        let current = activeCursors
        let expanded = current.map { cursor -> TextCursor in
            let lines = text.lineRange(for: cursor.range)
            guard lines == cursor.range, NSMaxRange(lines) < text.length else { return TextCursor(selecting: lines) }
            let next = text.lineRange(for: NSRange(location: NSMaxRange(lines), length: 0))
            return TextCursor(selecting: NSUnionRange(lines, next))
        }
        setCursors(expanded, primaryNear: expanded[min(primaryIndex, expanded.count - 1)].range.location)
    }

    @discardableResult
    func copySelections() -> Bool {
        let text = string as NSString
        let parts = cursors.filter { !$0.isEmpty }.map { text.substring(with: $0.range) }
        guard !parts.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: "\n"), forType: .string)
        return true
    }

    func pasteIntoCursors() {
        guard isEditable, let pasted = NSPasteboard.general.string(forType: .string) else { return }
        applyMultiCursor(
            MultiCursor.replace(cursors, with: MultiCursor.pieces(forPasting: pasted, cursorCount: cursors.count)))
    }

    func drawExtraSelections(in rect: NSRect) {
        guard hasMultipleCursors, let layoutManager, let textContainer,
            let color = selectedTextAttributes[.backgroundColor] as? NSColor
        else { return }
        color.setFill()
        let origin = textContainerOrigin
        for (index, cursor) in cursors.enumerated() where index != primaryIndex && !cursor.isEmpty {
            let glyphs = layoutManager.glyphRange(forCharacterRange: cursor.range, actualCharacterRange: nil)
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { enclosing, _ in
                let shifted = enclosing.offsetBy(dx: origin.x, dy: origin.y)
                if shifted.intersects(rect) { shifted.fill() }
            }
        }
    }

    func drawExtraCarets(in rect: NSRect) {
        guard hasMultipleCursors else { return }
        insertionPointColor.setFill()
        for (index, cursor) in cursors.enumerated() where index != primaryIndex || !cursor.isEmpty {
            guard let caret = caretRect(at: cursor.head), caret.intersects(rect) else { continue }
            caret.fill()
        }
    }

    func caretRect(at location: Int) -> NSRect? {
        guard let layoutManager, let textContainer, let storage = textStorage else { return nil }
        let length = storage.length
        var rect: NSRect
        if location >= length {
            let extra = layoutManager.extraLineFragmentRect
            if !extra.isEmpty {
                rect = NSRect(x: extra.minX, y: extra.minY, width: 0, height: extra.height)
            } else if length > 0 {
                let glyph = layoutManager.glyphIndexForCharacter(at: length - 1)
                let last = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
                rect = NSRect(x: last.maxX, y: last.minY, width: 0, height: last.height)
            } else {
                let height = font.map { $0.ascender - $0.descender + $0.leading } ?? 16
                rect = NSRect(x: 0, y: 0, width: 0, height: height)
            }
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: location)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let point = layoutManager.location(forGlyphAt: glyph)
            rect = NSRect(x: fragment.minX + point.x, y: fragment.minY, width: 0, height: fragment.height)
        }
        rect.size.width = Layout.caretWidth
        return rect.offsetBy(dx: textContainerOrigin.x - Layout.caretWidth / 2, dy: textContainerOrigin.y)
    }
}
