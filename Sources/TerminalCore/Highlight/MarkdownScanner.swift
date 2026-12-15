import Foundation

struct MarkdownScanner {
    private static let maximumHeadingLevel = 6
    private static let fenceLength = 3
    private static let maximumInlineSpan = 4096

    private struct Fence {
        let marker: UInt16
        let length: Int
        let language: SyntaxLanguage?
        let contentStart: Int
    }

    private let units: [UInt16]
    private let cursor: LineCursor
    private var tokens = TokenList()
    private var fence: Fence?

    private init(units: [UInt16]) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
    }

    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        var scanner = MarkdownScanner(units: units)
        var lineStart = 0
        while lineStart < units.count {
            let lineEnd = scanner.cursor.lineEnd(from: lineStart)
            scanner.line(lineStart, lineEnd)
            lineStart = lineEnd + 1
        }
        if let open = scanner.fence { scanner.fencedContent(open, end: units.count) }
        return scanner.tokens.tokens
    }

    private mutating func line(_ start: Int, _ end: Int) {
        let contentStart = cursor.skipBlanks(from: start, to: end)
        let contentEnd = cursor.contentEnd(from: contentStart, lineEnd: end)
        if let open = fence {
            if fenceLength(at: contentStart, end: contentEnd, marker: open.marker) >= open.length {
                fencedContent(open, end: start)
                tokens.add(.punctuation, contentStart, contentEnd)
                fence = nil
            }
            return
        }
        guard contentStart < contentEnd else { return }
        let first = units[contentStart]
        if first == CodeUnit.backtick || first == CodeUnit.tilde {
            let length = fenceLength(at: contentStart, end: contentEnd, marker: first)
            if length >= Self.fenceLength {
                tokens.add(.punctuation, contentStart, contentEnd)
                let info = String(decoding: units[(contentStart + length)..<contentEnd], as: UTF16.self)
                fence = Fence(
                    marker: first, length: length,
                    language: SyntaxLanguage.fromFenceInfo(info.trimmingCharacters(in: .whitespaces)),
                    contentStart: min(end + 1, units.count))
                return
            }
        }
        if first == CodeUnit.hash, let level = headingLevel(at: contentStart, end: contentEnd),
            level <= Self.maximumHeadingLevel
        {
            tokens.add(.heading, contentStart, contentEnd)
            return
        }
        if isThematicBreak(contentStart, contentEnd) {
            tokens.add(.punctuation, contentStart, contentEnd)
            return
        }
        var index = contentStart
        while index < contentEnd && units[index] == CodeUnit.greater {
            tokens.add(.punctuation, index, index + 1)
            index = cursor.skipBlanks(from: index + 1, to: contentEnd)
        }
        if let markerEnd = listMarkerEnd(at: index, end: contentEnd) {
            tokens.add(.punctuation, index, markerEnd)
            index = cursor.skipBlanks(from: markerEnd, to: contentEnd)
        }
        inline(from: index, end: contentEnd)
    }

    private mutating func fencedContent(_ open: Fence, end: Int) {
        guard end > open.contentStart else { return }
        guard let language = open.language else {
            tokens.add(.string, open.contentStart, end)
            return
        }
        let inner = SyntaxHighlighter.tokens(units: Array(units[open.contentStart..<end]), language: language)
        tokens.append(contentsOf: inner, offset: open.contentStart)
    }

    private func fenceLength(at start: Int, end: Int, marker: UInt16) -> Int {
        var index = start
        while index < end && units[index] == marker { index += 1 }
        return index - start
    }

    private func headingLevel(at start: Int, end: Int) -> Int? {
        var index = start
        while index < end && units[index] == CodeUnit.hash { index += 1 }
        guard index == end || CodeUnit.isBlank(units[index]) else { return nil }
        return index - start
    }

    private func isThematicBreak(_ start: Int, _ end: Int) -> Bool {
        let marker = units[start]
        guard marker == CodeUnit.minus || marker == CodeUnit.asterisk || marker == CodeUnit.underscore else {
            return false
        }
        var markers = 0
        for index in start..<end {
            if units[index] == marker {
                markers += 1
            } else if !CodeUnit.isBlank(units[index]) {
                return false
            }
        }
        return markers >= Self.fenceLength
    }

    private func listMarkerEnd(at start: Int, end: Int) -> Int? {
        guard start < end else { return nil }
        let first = units[start]
        var markerEnd = start
        if first == CodeUnit.minus || first == CodeUnit.asterisk || first == CodeUnit.plus {
            markerEnd = start + 1
        } else if CodeUnit.isDigit(first) {
            while markerEnd < end && CodeUnit.isDigit(units[markerEnd]) { markerEnd += 1 }
            guard markerEnd < end && (units[markerEnd] == CodeUnit.dot || units[markerEnd] == CodeUnit.closeParen)
            else { return nil }
            markerEnd += 1
        } else {
            return nil
        }
        guard markerEnd == end || CodeUnit.isBlank(units[markerEnd]) else { return nil }
        let checkbox = cursor.skipBlanks(from: markerEnd, to: end)
        if checkbox + 2 < end && units[checkbox] == CodeUnit.openBracket && units[checkbox + 2] == CodeUnit.closeBracket
        {
            return checkbox + 3
        }
        return markerEnd
    }

    private mutating func inline(from start: Int, end: Int) {
        var index = start
        while index < end {
            let unit = units[index]
            let reach = min(end, index + Self.maximumInlineSpan)
            switch unit {
            case CodeUnit.backslash:
                index += 2
            case CodeUnit.backtick:
                index = codeSpan(at: index, end: reach)
            case CodeUnit.asterisk, CodeUnit.underscore:
                index = emphasis(at: index, end: reach)
            case CodeUnit.bang where index + 1 < end && units[index + 1] == CodeUnit.openBracket:
                index = link(at: index + 1, start: index, end: reach)
            case CodeUnit.openBracket:
                index = link(at: index, start: index, end: reach)
            case CodeUnit.less:
                index = autolink(at: index, end: reach)
            default:
                index += 1
            }
        }
    }

    private mutating func codeSpan(at start: Int, end: Int) -> Int {
        let length = fenceLength(at: start, end: end, marker: CodeUnit.backtick)
        var index = start + length
        while index < end {
            if units[index] == CodeUnit.backtick {
                let closing = fenceLength(at: index, end: end, marker: CodeUnit.backtick)
                if closing == length {
                    tokens.add(.string, start, index + closing)
                    return index + closing
                }
                index += closing
            } else {
                index += 1
            }
        }
        return start + length
    }

    private mutating func emphasis(at start: Int, end: Int) -> Int {
        let marker = units[start]
        let length = min(fenceLength(at: start, end: end, marker: marker), 2)
        let contentStart = start + length
        guard contentStart < end && !CodeUnit.isBlank(units[contentStart]) else { return contentStart }
        if marker == CodeUnit.underscore && start > 0 && CodeUnit.isIdentifierPart(units[start - 1]) {
            return contentStart
        }
        var index = contentStart + 1
        while index + length <= end {
            if units[index] == marker && fenceLength(at: index, end: end, marker: marker) >= length
                && !CodeUnit.isBlank(units[index - 1])
            {
                tokens.add(.emphasis, start, index + length)
                return index + length
            }
            if units[index] == CodeUnit.backtick { return contentStart }
            index += 1
        }
        return contentStart
    }

    private mutating func link(at bracket: Int, start: Int, end: Int) -> Int {
        var index = bracket + 1
        var depth = 1
        while index < end && depth > 0 {
            if units[index] == CodeUnit.openBracket { depth += 1 }
            if units[index] == CodeUnit.closeBracket { depth -= 1 }
            index += 1
        }
        guard depth == 0 else { return bracket + 1 }
        guard index < end && (units[index] == CodeUnit.openParen || units[index] == CodeUnit.openBracket) else {
            return bracket + 1
        }
        let close = units[index] == CodeUnit.openParen ? CodeUnit.closeParen : CodeUnit.closeBracket
        let targetEnd = cursor.balancedEnd(from: index, open: units[index], close: close, limit: end)
        tokens.add(.link, start, targetEnd)
        return targetEnd
    }

    private mutating func autolink(at start: Int, end: Int) -> Int {
        var index = start + 1
        var sawColon = false
        while index < end && units[index] != CodeUnit.greater && !CodeUnit.isBlank(units[index]) {
            if units[index] == CodeUnit.colon || units[index] == CodeUnit.at { sawColon = true }
            index += 1
        }
        guard sawColon && index < end && units[index] == CodeUnit.greater else { return start + 1 }
        tokens.add(.link, start, index + 1)
        return index + 1
    }
}
