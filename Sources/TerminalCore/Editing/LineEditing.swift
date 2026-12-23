import Foundation

public enum IndentStyle: Equatable, Sendable {
    case tabs
    case spaces(Int)

    public static let sampledLines = 400
    public static let fallbackWidth = 4

    public var unit: String {
        switch self {
        case .tabs: return "\t"
        case .spaces(let width): return String(repeating: " ", count: width)
        }
    }

    public static func detect(in text: NSString) -> IndentStyle {
        var tabbed = 0
        var widths: [Int: Int] = [:]
        var location = 0
        var seen = 0
        var previousIndent = 0
        while location < text.length, seen < sampledLines {
            var end = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            var indent = 0
            var index = location
            var usesTab = false
            while index < contentsEnd {
                let unit = text.character(at: index)
                if unit == 0x09 { usesTab = true } else if unit != 0x20 { break }
                indent += 1
                index += 1
            }
            if index < contentsEnd {
                if usesTab {
                    tabbed += 1
                } else {
                    let step = indent - previousIndent
                    if step > 0, step <= 8 { widths[step, default: 0] += 1 }
                    previousIndent = indent
                }
            }
            seen += 1
            location = end
        }
        let spaced = widths.values.reduce(0, +)
        if tabbed > spaced { return .tabs }
        guard let width = widths.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key else {
            return .spaces(fallbackWidth)
        }
        return .spaces(width)
    }
}

public enum LineEditing {
    private static let openers: Set<unichar> = [0x28, 0x5B, 0x7B]
    private static let pairs: [unichar: unichar] = [0x28: 0x29, 0x5B: 0x5D, 0x7B: 0x7D]
    private static let quotes: Set<unichar> = [0x22, 0x27, 0x60]

    public static func lineBlocks(of cursors: [TextCursor], in text: NSString) -> [NSRange] {
        let blocks = cursors.map { cursor -> NSRange in
            var range = cursor.range
            if range.length > 0, MultiCursor.lineStart(of: NSMaxRange(range), in: text) == NSMaxRange(range) {
                range.length -= 1
            }
            return text.lineRange(for: range)
        }
        var merged: [NSRange] = []
        for block in blocks.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, block.location <= NSMaxRange(last), last.length > 0 {
                merged[merged.count - 1] = NSUnionRange(last, block)
            } else if merged.last != block {
                merged.append(block)
            }
        }
        return merged
    }

    public static func lineStarts(in blocks: [NSRange], of text: NSString) -> [Int] {
        var starts: [Int] = []
        for block in blocks {
            var location = block.location
            repeat {
                starts.append(location)
                location = NSMaxRange(text.lineRange(for: NSRange(location: location, length: 0)))
            } while location < NSMaxRange(block)
        }
        return starts
    }

    public static func spansSeveralLines(_ cursors: [TextCursor], in text: NSString) -> Bool {
        cursors.contains { cursor in
            let range = cursor.range
            return range.length > 0
                && MultiCursor.lineStart(of: range.location, in: text)
                    != MultiCursor.lineStart(of: NSMaxRange(range) - 1, in: text)
        }
    }

    public static func tab(_ cursors: [TextCursor], style: IndentStyle, in text: NSString) -> MultiCursorResult {
        if spansSeveralLines(cursors, in: text) { return indent(cursors, style: style, in: text) }
        let pieces = cursors.map { cursor -> String in
            guard case .spaces(let width) = style, width > 0 else { return "\t" }
            let column = cursor.range.location - MultiCursor.lineStart(of: cursor.range.location, in: text)
            return String(repeating: " ", count: width - column % width)
        }
        return MultiCursor.replace(cursors, with: pieces)
    }

    public static func indent(_ cursors: [TextCursor], style: IndentStyle, in text: NSString) -> MultiCursorResult {
        let starts = lineStarts(in: lineBlocks(of: cursors, in: text), of: text)
        let edits = starts.filter { !isBlankLine(at: $0, in: text) }.map {
            TextEdit(range: NSRange(location: $0, length: 0), replacement: style.unit)
        }
        return MultiCursorResult(edits: edits, cursors: shifted(cursors, by: edits, pushingAtInsertion: false))
    }

    public static func outdent(_ cursors: [TextCursor], style: IndentStyle, in text: NSString) -> MultiCursorResult {
        let width: Int
        switch style {
        case .tabs: width = IndentStyle.fallbackWidth
        case .spaces(let spaces): width = spaces
        }
        let starts = lineStarts(in: lineBlocks(of: cursors, in: text), of: text)
        let edits = starts.compactMap { start -> TextEdit? in
            guard start < text.length else { return nil }
            if text.character(at: start) == 0x09 {
                return TextEdit(range: NSRange(location: start, length: 1), replacement: "")
            }
            var count = 0
            while count < width, start + count < text.length, text.character(at: start + count) == 0x20 { count += 1 }
            return count > 0 ? TextEdit(range: NSRange(location: start, length: count), replacement: "") : nil
        }
        return MultiCursorResult(edits: edits, cursors: shifted(cursors, by: edits, pushingAtInsertion: true))
    }

    public static func newline(_ cursors: [TextCursor], style: IndentStyle, in text: NSString) -> MultiCursorResult {
        let pieces = cursors.map { cursor -> String in
            let location = cursor.range.location
            let start = MultiCursor.lineStart(of: location, in: text)
            var end = start
            while end < location, text.character(at: end) == 0x20 || text.character(at: end) == 0x09 { end += 1 }
            var indentation = text.substring(with: NSRange(location: start, length: end - start))
            var before = location
            while before > end, text.character(at: before - 1) == 0x20 { before -= 1 }
            if before > end, openers.contains(text.character(at: before - 1)) { indentation += style.unit }
            return "\n" + indentation
        }
        return MultiCursor.replace(cursors, with: pieces)
    }

    public static func toggleComment(_ cursors: [TextCursor], prefix: String, in text: NSString) -> MultiCursorResult {
        let marker = prefix as NSString
        let starts = lineStarts(in: lineBlocks(of: cursors, in: text), of: text)
        let lines = starts.filter { !isBlankLine(at: $0, in: text) }
        guard !lines.isEmpty else {
            let edits = starts.prefix(1).map {
                TextEdit(range: NSRange(location: contentStart(at: $0, in: text), length: 0), replacement: prefix + " ")
            }
            return MultiCursorResult(edits: edits, cursors: shifted(cursors, by: edits, pushingAtInsertion: true))
        }
        let commented = lines.allSatisfy { hasPrefix(marker, at: contentStart(at: $0, in: text), in: text) }
        let edits: [TextEdit]
        if commented {
            edits = lines.map { start in
                let content = contentStart(at: start, in: text)
                var length = marker.length
                if content + length < text.length, text.character(at: content + length) == 0x20 { length += 1 }
                return TextEdit(range: NSRange(location: content, length: length), replacement: "")
            }
        } else {
            let column = lines.map { contentStart(at: $0, in: text) - $0 }.min() ?? 0
            edits = lines.map {
                TextEdit(range: NSRange(location: $0 + column, length: 0), replacement: prefix + " ")
            }
        }
        return MultiCursorResult(edits: edits, cursors: shifted(cursors, by: edits, pushingAtInsertion: true))
    }

    public static func moveLines(_ cursors: [TextCursor], down: Bool, in text: NSString) -> MultiCursorResult? {
        let blocks = lineBlocks(of: cursors, in: text)
        var edits: [TextEdit] = []
        var offsets: [(block: NSRange, offset: Int)] = []
        for block in blocks {
            if down {
                guard endsWithTerminator(block, in: text) else { return nil }
                let neighbour = text.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
                let swapped = swap(first: block, second: neighbour, in: text)
                edits.append(TextEdit(range: NSUnionRange(block, neighbour), replacement: swapped.text))
                offsets.append((block, swapped.firstLength))
            } else {
                guard block.location > 0 else { return nil }
                let neighbour = text.lineRange(for: NSRange(location: block.location - 1, length: 0))
                let swapped = swap(first: neighbour, second: block, in: text)
                edits.append(TextEdit(range: NSUnionRange(neighbour, block), replacement: swapped.text))
                offsets.append((block, -neighbour.length))
            }
        }
        let moved = cursors.map { cursor -> TextCursor in
            guard let entry = offsets.first(where: { contains($0.block, cursor.range) }) else { return cursor }
            return TextCursor(
                anchor: min(cursor.anchor + entry.offset, text.length),
                head: min(cursor.head + entry.offset, text.length))
        }
        return MultiCursorResult(edits: edits, cursors: moved)
    }

    public static func duplicateLines(_ cursors: [TextCursor], movingCursors: Bool = true, in text: NSString)
        -> MultiCursorResult
    {
        var edits: [TextEdit] = []
        var result = cursors
        var delta = 0
        for block in lineBlocks(of: cursors, in: text) {
            let content = text.substring(with: block)
            let terminated = endsWithTerminator(block, in: text)
            let copy = terminated ? content : "\n" + content
            let length = (copy as NSString).length
            edits.append(TextEdit(range: NSRange(location: NSMaxRange(block), length: 0), replacement: copy))
            for index in cursors.indices where contains(block, cursors[index].range) {
                result[index] = TextCursor(
                    anchor: cursors[index].anchor + delta + length, head: cursors[index].head + delta + length)
            }
            delta += length
        }
        return MultiCursorResult(edits: edits, cursors: movingCursors ? result : cursors)
    }

    public static func pairing(
        typing typed: String, at cursor: TextCursor, pendingClosers: Int, pairsQuotes: Bool, in text: NSString
    ) -> (result: MultiCursorResult, pendingClosers: Int)? {
        let units = typed as NSString
        guard units.length == 1 else { return nil }
        let unit = units.character(at: 0)
        let range = cursor.range
        let next: unichar? = NSMaxRange(range) < text.length ? text.character(at: NSMaxRange(range)) : nil
        let isQuote = quotes.contains(unit)
        guard let closer = pairs[unit] ?? (isQuote && (pairsQuotes || range.length > 0) ? unit : nil) else {
            guard pendingClosers > 0, range.length == 0, next == unit, pairs.values.contains(unit) else { return nil }
            return (MultiCursorResult(edits: [], cursors: [TextCursor(at: range.location + 1)]), pendingClosers - 1)
        }
        let closing = String(utf16CodeUnits: [closer], count: 1)
        if range.length > 0 {
            let inner = text.substring(with: range)
            let edit = TextEdit(range: range, replacement: typed + inner + closing)
            let selection = TextCursor(anchor: range.location + 1, head: NSMaxRange(range) + 1)
            return (MultiCursorResult(edits: [edit], cursors: [selection]), 0)
        }
        if isQuote, pendingClosers > 0, next == unit {
            return (MultiCursorResult(edits: [], cursors: [TextCursor(at: range.location + 1)]), pendingClosers - 1)
        }
        guard next.map({ isBoundary($0) }) ?? true else { return nil }
        if isQuote, range.location > 0 {
            let previous = text.character(at: range.location - 1)
            if MultiCursor.isWord(previous) || previous == unit { return nil }
        }
        let edit = TextEdit(range: range, replacement: typed + closing)
        return (MultiCursorResult(edits: [edit], cursors: [TextCursor(at: range.location + 1)]), pendingClosers + 1)
    }

    public static func pairDeletion(at cursor: TextCursor, pendingClosers: Int, in text: NSString) -> MultiCursorResult?
    {
        let location = cursor.head
        guard cursor.isEmpty, pendingClosers > 0, location > 0, location < text.length else { return nil }
        let opener = text.character(at: location - 1)
        let expected = pairs[opener] ?? (quotes.contains(opener) ? opener : nil)
        guard let expected, text.character(at: location) == expected else { return nil }
        let edit = TextEdit(range: NSRange(location: location - 1, length: 2), replacement: "")
        return MultiCursorResult(edits: [edit], cursors: [TextCursor(at: location - 1)])
    }

    public static func shifted(_ cursors: [TextCursor], by edits: [TextEdit], pushingAtInsertion: Bool)
        -> [TextCursor]
    {
        let ordered = edits.sorted { $0.range.location < $1.range.location }
        func moved(_ position: Int, isSelectionStart: Bool) -> Int {
            var delta = 0
            for edit in ordered {
                let length = (edit.replacement as NSString).length
                let end = NSMaxRange(edit.range)
                if edit.range.length == 0, edit.range.location == position {
                    if pushingAtInsertion || !isSelectionStart { delta += length }
                } else if position >= end {
                    delta += length - edit.range.length
                } else if position > edit.range.location {
                    return edit.range.location + delta + length
                } else {
                    break
                }
            }
            return position + delta
        }
        return cursors.map { cursor in
            if cursor.isEmpty {
                let position = moved(cursor.head, isSelectionStart: false)
                return TextCursor(at: position)
            }
            let start = min(cursor.anchor, cursor.head)
            return TextCursor(
                anchor: moved(cursor.anchor, isSelectionStart: cursor.anchor == start),
                head: moved(cursor.head, isSelectionStart: cursor.head == start))
        }
    }

    private static func isBoundary(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || pairs.values.contains(unit) || unit == 0x2C
            || unit == 0x3B
    }

    private static func contains(_ block: NSRange, _ range: NSRange) -> Bool {
        range.location >= block.location && NSMaxRange(range) <= NSMaxRange(block)
    }

    private static func endsWithTerminator(_ block: NSRange, in text: NSString) -> Bool {
        guard block.length > 0 else { return false }
        let last = text.character(at: NSMaxRange(block) - 1)
        return last == 0x0A || last == 0x0D
    }

    private static func swap(first: NSRange, second: NSRange, in text: NSString) -> (text: String, firstLength: Int) {
        let head = text.substring(with: first) as NSString
        let tail = text.substring(with: second)
        if endsWithTerminator(second, in: text) { return (tail + (head as String), (tail as NSString).length) }
        var end = 0
        var contentsEnd = 0
        text.getLineStart(
            nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(first) - 1, length: 0))
        let ending = text.substring(with: NSRange(location: contentsEnd, length: end - contentsEnd))
        let moved = tail + ending
        return (moved + head.substring(to: head.length - (ending as NSString).length), (moved as NSString).length)
    }

    private static func isBlankLine(at start: Int, in text: NSString) -> Bool {
        let content = contentStart(at: start, in: text)
        return content >= text.length || text.character(at: content) == 0x0A || text.character(at: content) == 0x0D
    }

    private static func contentStart(at start: Int, in text: NSString) -> Int {
        var index = start
        while index < text.length, text.character(at: index) == 0x20 || text.character(at: index) == 0x09 { index += 1 }
        return index
    }

    private static func hasPrefix(_ marker: NSString, at location: Int, in text: NSString) -> Bool {
        guard location + marker.length <= text.length else { return false }
        return text.substring(with: NSRange(location: location, length: marker.length)) == marker as String
    }
}
