import Foundation

public struct TextCursor: Equatable, Sendable {
    public var anchor: Int
    public var head: Int

    public init(anchor: Int, head: Int) {
        self.anchor = anchor
        self.head = head
    }

    public init(at location: Int) {
        self.init(anchor: location, head: location)
    }

    public init(selecting range: NSRange) {
        self.init(anchor: range.location, head: NSMaxRange(range))
    }

    public var range: NSRange {
        NSRange(location: min(anchor, head), length: abs(head - anchor))
    }

    public var isEmpty: Bool { anchor == head }
}

public struct TextEdit: Equatable, Sendable {
    public let range: NSRange
    public let replacement: String

    public init(range: NSRange, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

public struct MultiCursorResult: Equatable, Sendable {
    public let edits: [TextEdit]
    public let cursors: [TextCursor]
}

public enum CursorMotion: Sendable {
    case left
    case right
    case up
    case down
    case wordLeft
    case wordRight
    case lineStart
    case lineEnd
}

public enum MultiCursor {
    public static func normalized(_ cursors: [TextCursor]) -> [TextCursor] {
        let sorted = cursors.sorted { $0.range.location < $1.range.location }
        var merged: [TextCursor] = []
        for cursor in sorted {
            guard let last = merged.last else {
                merged.append(cursor)
                continue
            }
            let previous = last.range
            let current = cursor.range
            guard current.location < NSMaxRange(previous) || current.location == previous.location else {
                merged.append(cursor)
                continue
            }
            let union = NSUnionRange(previous, current)
            let forward = last.head >= last.anchor
            merged[merged.count - 1] =
                forward
                ? TextCursor(anchor: union.location, head: NSMaxRange(union))
                : TextCursor(anchor: NSMaxRange(union), head: union.location)
        }
        return merged
    }

    public static func pieces(forPasting text: String, cursorCount: Int) -> [String] {
        let lines = text.hasSuffix("\n") ? String(text.dropLast()) : text
        let split = lines.components(separatedBy: "\n")
        guard cursorCount > 1, split.count == cursorCount else {
            return Array(repeating: text, count: cursorCount)
        }
        return split
    }

    public static func replace(_ cursors: [TextCursor], with pieces: [String]) -> MultiCursorResult {
        var edits: [TextEdit] = []
        var result: [TextCursor] = []
        var delta = 0
        for (index, cursor) in cursors.enumerated() {
            let piece = pieces.indices.contains(index) ? pieces[index] : pieces.last ?? ""
            let range = cursor.range
            let length = (piece as NSString).length
            edits.append(TextEdit(range: range, replacement: piece))
            result.append(TextCursor(at: range.location + delta + length))
            delta += length - range.length
        }
        return MultiCursorResult(edits: edits, cursors: result)
    }

    public static func insert(_ text: String, at cursors: [TextCursor]) -> MultiCursorResult {
        replace(cursors, with: Array(repeating: text, count: cursors.count))
    }

    public static func deleteBackward(_ cursors: [TextCursor], in text: NSString, byWord: Bool = false)
        -> MultiCursorResult
    {
        delete(cursors) { cursor in
            guard cursor.head > 0 else { return NSRange(location: 0, length: 0) }
            let start = byWord ? wordBoundary(before: cursor.head, in: text) : previous(cursor.head, in: text)
            return NSRange(location: start, length: cursor.head - start)
        }
    }

    public static func deleteForward(_ cursors: [TextCursor], in text: NSString, byWord: Bool = false)
        -> MultiCursorResult
    {
        delete(cursors) { cursor in
            guard cursor.head < text.length else { return NSRange(location: cursor.head, length: 0) }
            let end = byWord ? wordBoundary(after: cursor.head, in: text) : next(cursor.head, in: text)
            return NSRange(location: cursor.head, length: end - cursor.head)
        }
    }

    public static func deleteToLineStart(_ cursors: [TextCursor], in text: NSString) -> MultiCursorResult {
        delete(cursors) { cursor in
            let start = lineStart(of: cursor.head, in: text)
            let from = start == cursor.head ? previous(cursor.head, in: text) : start
            return NSRange(location: from, length: cursor.head - from)
        }
    }

    private static func delete(_ cursors: [TextCursor], range: (TextCursor) -> NSRange) -> MultiCursorResult {
        let ranges = cursors.map { $0.isEmpty ? range($0) : $0.range }
        let targets = normalized(ranges.map { TextCursor(selecting: $0) })
        return replace(targets, with: Array(repeating: "", count: targets.count))
    }

    public static func move(_ cursors: [TextCursor], _ motion: CursorMotion, extending: Bool, in text: NSString)
        -> [TextCursor]
    {
        let moved = cursors.map { cursor -> TextCursor in
            if !extending && !cursor.isEmpty {
                switch motion {
                case .left, .up, .wordLeft: return TextCursor(at: cursor.range.location)
                case .right, .down, .wordRight: return TextCursor(at: NSMaxRange(cursor.range))
                case .lineStart, .lineEnd: break
                }
            }
            let head = target(of: cursor.head, motion, in: text)
            return extending ? TextCursor(anchor: cursor.anchor, head: head) : TextCursor(at: head)
        }
        return normalized(moved)
    }

    public static func target(of location: Int, _ motion: CursorMotion, in text: NSString) -> Int {
        switch motion {
        case .left: return previous(location, in: text)
        case .right: return next(location, in: text)
        case .wordLeft: return wordBoundary(before: location, in: text)
        case .wordRight: return wordBoundary(after: location, in: text)
        case .lineStart: return lineStart(of: location, in: text)
        case .lineEnd: return lineEnd(of: location, in: text)
        case .up, .down:
            return vertical(from: location, down: motion == .down, in: text) ?? (motion == .down ? text.length : 0)
        }
    }

    public static func vertical(from location: Int, down: Bool, in text: NSString) -> Int? {
        let start = lineStart(of: location, in: text)
        let column = location - start
        if down {
            var end = 0
            var contentsEnd = 0
            text.getLineStart(
                nil, end: &end, contentsEnd: &contentsEnd,
                for: NSRange(location: min(location, text.length), length: 0))
            guard end > contentsEnd else { return nil }
            return snapped(min(end + column, lineEnd(of: end, in: text)), in: text)
        }
        guard start > 0 else { return nil }
        let previousStart = lineStart(of: start - 1, in: text)
        return snapped(min(previousStart + column, lineEnd(of: previousStart, in: text)), in: text)
    }

    private static func snapped(_ location: Int, in text: NSString) -> Int {
        guard location > 0, location < text.length else { return location }
        return text.rangeOfComposedCharacterSequence(at: location).location
    }

    public static func addingVertical(_ cursors: [TextCursor], down: Bool, in text: NSString) -> [TextCursor] {
        guard let edge = down ? cursors.max(by: { $0.head < $1.head }) : cursors.min(by: { $0.head < $1.head }),
            let location = vertical(from: edge.head, down: down, in: text)
        else { return cursors }
        return normalized(cursors + [TextCursor(at: location)])
    }

    public static func lineStart(of location: Int, in text: NSString) -> Int {
        text.lineRange(for: NSRange(location: min(location, text.length), length: 0)).location
    }

    public static func lineEnd(of location: Int, in text: NSString) -> Int {
        var end = 0
        var contentsEnd = 0
        text.getLineStart(
            nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: min(location, text.length), length: 0))
        return contentsEnd
    }

    static func previous(_ location: Int, in text: NSString) -> Int {
        guard location > 0 else { return 0 }
        return text.rangeOfComposedCharacterSequence(at: location - 1).location
    }

    static func next(_ location: Int, in text: NSString) -> Int {
        guard location < text.length else { return text.length }
        return NSMaxRange(text.rangeOfComposedCharacterSequence(at: location))
    }

    static func isWord(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return true }
        return scalar == "_" || scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    static func wordBoundary(before location: Int, in text: NSString) -> Int {
        var index = location
        while index > 0, !isWord(text.character(at: index - 1)) { index -= 1 }
        while index > 0, isWord(text.character(at: index - 1)) { index -= 1 }
        return index
    }

    static func wordBoundary(after location: Int, in text: NSString) -> Int {
        var index = location
        while index < text.length, !isWord(text.character(at: index)) { index += 1 }
        while index < text.length, isWord(text.character(at: index)) { index += 1 }
        return index
    }

    public static func wordRange(at location: Int, in text: NSString) -> NSRange? {
        var start = min(location, text.length)
        var end = start
        while start > 0, isWord(text.character(at: start - 1)) { start -= 1 }
        while end < text.length, isWord(text.character(at: end)) { end += 1 }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    public static func occurrences(of needle: String, in text: NSString) -> [NSRange] {
        let length = (needle as NSString).length
        guard length > 0 else { return [] }
        var found: [NSRange] = []
        var searchRange = NSRange(location: 0, length: text.length)
        while searchRange.length > 0 {
            let match = text.range(of: needle, options: [.literal], range: searchRange)
            guard match.location != NSNotFound else { break }
            found.append(match)
            let next = NSMaxRange(match)
            searchRange = NSRange(location: next, length: text.length - next)
        }
        return found
    }

    public static func nextOccurrence(of needle: String, after location: Int, in text: NSString, skipping: [NSRange])
        -> NSRange?
    {
        let all = occurrences(of: needle, in: text).filter { candidate in
            !skipping.contains { NSIntersectionRange($0, candidate).length > 0 || $0 == candidate }
        }
        return all.first { $0.location >= location } ?? all.first
    }

    public static func lineEdits(deletingLinesOf cursors: [TextCursor], in text: NSString) -> MultiCursorResult {
        let blocks = cursors.map { cursor -> NSRange in
            var range = cursor.range
            if range.length > 0, lineStart(of: NSMaxRange(range), in: text) == NSMaxRange(range) {
                range.length -= 1
            }
            return text.lineRange(for: range)
        }
        var merged: [NSRange] = []
        for block in blocks.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, block.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, block)
            } else {
                merged.append(block)
            }
        }
        var edits: [TextEdit] = []
        var result: [TextCursor] = []
        var delta = 0
        for block in merged {
            var range = block
            if NSMaxRange(range) == text.length, range.location > 0,
                text.character(at: NSMaxRange(range) - 1) != 0x0A
            {
                range = NSRange(location: range.location - 1, length: range.length + 1)
            }
            edits.append(TextEdit(range: range, replacement: ""))
            let location = range.location + delta
            result.append(TextCursor(at: location))
            delta -= range.length
        }
        let final = text.replacingEdits(edits)
        let clamped = result.map { TextCursor(at: lineStart(of: min($0.head, final.length), in: final)) }
        return MultiCursorResult(edits: edits, cursors: normalized(clamped))
    }
}

extension NSString {
    public func replacingEdits(_ edits: [TextEdit]) -> NSString {
        let copy = NSMutableString(string: self)
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            copy.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return copy
    }
}
