import Foundation

struct MarkupScanner {
    private static let entityLimit = 12
    private static let commentOpen = Array("<!--".utf16)
    private static let commentClose = Array("-->".utf16)
    private static let cdataOpen = Array("<![CDATA[".utf16)
    private static let cdataClose = Array("]]>".utf16)
    private static let processingClose = Array("?>".utf16)
    private static let embeddedLanguages: [(tag: String, language: SyntaxLanguage)] = [
        ("script", .javascript), ("style", .css),
    ]

    private struct Tag {
        let nameStart: Int
        let nameEnd: Int
        let end: Int
        let isOpening: Bool
    }

    private let units: [UInt16]
    private let cursor: LineCursor
    private let isHTML: Bool
    private var tokens = TokenList()

    private init(units: [UInt16], isHTML: Bool) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
        self.isHTML = isHTML
    }

    static func tokens(_ units: [UInt16], isHTML: Bool) -> [SyntaxToken] {
        var scanner = MarkupScanner(units: units, isHTML: isHTML)
        scanner.run()
        return scanner.tokens.tokens
    }

    private mutating func run() {
        let count = units.count
        var index = 0
        while index < count {
            let unit = units[index]
            if unit == CodeUnit.ampersand {
                index = entity(at: index)
                continue
            }
            guard unit == CodeUnit.less && index + 1 < count else {
                index += 1
                continue
            }
            if cursor.hasPrefix(Self.commentOpen, at: index, limit: count) {
                let end = find(Self.commentClose, from: index + Self.commentOpen.count)
                tokens.add(.comment, index, end)
                index = end
            } else if cursor.hasPrefix(Self.cdataOpen, at: index, limit: count) {
                let end = find(Self.cdataClose, from: index + Self.cdataOpen.count)
                tokens.add(.string, index, end)
                index = end
            } else if units[index + 1] == CodeUnit.bang {
                let end = find([CodeUnit.greater], from: index + 2)
                tokens.add(.keyword, index, end)
                index = end
            } else if units[index + 1] == CodeUnit.slash || units[index + 1] == CodeUnit.question
                || CodeUnit.isIdentifierStart(units[index + 1])
            {
                let tag = tag(at: index)
                index = tag.end
                if isHTML && tag.isOpening { index = embedded(after: tag) }
            } else {
                index += 1
            }
        }
    }

    private func find(_ marker: [UInt16], from start: Int) -> Int {
        var index = start
        while index < units.count {
            if units[index] == marker[0] && cursor.hasPrefix(marker, at: index, limit: units.count) {
                return index + marker.count
            }
            index += 1
        }
        return units.count
    }

    private mutating func entity(at start: Int) -> Int {
        var index = start + 1
        let limit = min(units.count, start + Self.entityLimit)
        while index < limit && (CodeUnit.isIdentifierPart(units[index]) || units[index] == CodeUnit.hash) {
            index += 1
        }
        guard index < limit && index > start + 1 && units[index] == CodeUnit.semicolon else { return start + 1 }
        tokens.add(.constant, start, index + 1)
        return index + 1
    }

    private func isNameUnit(_ unit: UInt16) -> Bool {
        CodeUnit.isIdentifierPart(unit) || unit == CodeUnit.minus || unit == CodeUnit.colon || unit == CodeUnit.dot
    }

    private mutating func tag(at start: Int) -> Tag {
        let count = units.count
        var index = start + 1
        let marker = units[index]
        let isClosing = marker == CodeUnit.slash
        if isClosing || marker == CodeUnit.question { index += 1 }
        tokens.add(.punctuation, start, index)
        let nameStart = index
        while index < count && isNameUnit(units[index]) { index += 1 }
        tokens.add(.tag, nameStart, index)
        let nameEnd = index
        while index < count {
            let unit = units[index]
            if CodeUnit.isWhitespace(unit) {
                index += 1
            } else if unit == CodeUnit.greater {
                tokens.add(.punctuation, index, index + 1)
                return Tag(nameStart: nameStart, nameEnd: nameEnd, end: index + 1, isOpening: !isClosing)
            } else if (unit == CodeUnit.slash || unit == CodeUnit.question) && index + 1 < count
                && units[index + 1] == CodeUnit.greater
            {
                tokens.add(.punctuation, index, index + 2)
                return Tag(nameStart: nameStart, nameEnd: nameEnd, end: index + 2, isOpening: false)
            } else if unit == CodeUnit.equals {
                index = attributeValue(from: cursor.skipWhitespace(from: index + 1, to: count))
            } else if unit == CodeUnit.less {
                break
            } else {
                let attributeStart = index
                while index < count && !CodeUnit.isWhitespace(units[index]) && units[index] != CodeUnit.equals
                    && units[index] != CodeUnit.greater && units[index] != CodeUnit.slash
                    && units[index] != CodeUnit.less
                {
                    index += 1
                }
                if index == attributeStart { index += 1 }
                tokens.add(.attribute, attributeStart, index)
            }
        }
        return Tag(nameStart: nameStart, nameEnd: nameEnd, end: index, isOpening: false)
    }

    private mutating func attributeValue(from start: Int) -> Int {
        let count = units.count
        guard start < count else { return start }
        let quote = units[start]
        if quote == CodeUnit.doubleQuote || quote == CodeUnit.singleQuote {
            let end = cursor.quotedEnd(from: start, quote: quote, limit: count, escapes: false, multiline: true)
            tokens.add(.string, start, end)
            return end
        }
        var index = start
        while index < count && !CodeUnit.isWhitespace(units[index]) && units[index] != CodeUnit.greater { index += 1 }
        tokens.add(.string, start, index)
        return index
    }

    private mutating func embedded(after tag: Tag) -> Int {
        for candidate in Self.embeddedLanguages
        where cursor.matchesWord(candidate.tag, at: tag.nameStart, end: tag.nameEnd, caseInsensitive: true) {
            let closing = Array("</\(candidate.tag)".utf16)
            var index = tag.end
            while index < units.count {
                if units[index] == CodeUnit.less && matchesCaseInsensitive(closing, at: index) { break }
                index += 1
            }
            guard index > tag.end else { return tag.end }
            let inner = SyntaxHighlighter.tokens(units: Array(units[tag.end..<index]), language: candidate.language)
            tokens.append(contentsOf: inner, offset: tag.end)
            return index
        }
        return tag.end
    }

    private func matchesCaseInsensitive(_ marker: [UInt16], at index: Int) -> Bool {
        guard index + marker.count <= units.count else { return false }
        for offset in 0..<marker.count where CodeUnit.lowercased(units[index + offset]) != marker[offset] {
            return false
        }
        return true
    }
}

extension LineCursor {
    func skipWhitespace(from index: Int, to limit: Int) -> Int {
        var cursor = index
        while cursor < limit && CodeUnit.isWhitespace(units[cursor]) { cursor += 1 }
        return cursor
    }
}
