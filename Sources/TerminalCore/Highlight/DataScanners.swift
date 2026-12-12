import Foundation

enum JSONScanner {
    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        let count = units.count
        let cursor = LineCursor(units: units, end: count)
        var tokens = TokenList()
        var index = 0
        while index < count {
            let unit = units[index]
            if unit == CodeUnit.doubleQuote {
                let end = cursor.quotedEnd(
                    from: index, quote: CodeUnit.doubleQuote, limit: count, escapes: true, multiline: false)
                var after = end
                while after < count && CodeUnit.isWhitespace(units[after]) { after += 1 }
                tokens.add(after < count && units[after] == CodeUnit.colon ? .key : .string, index, end)
                index = end
            } else if unit == CodeUnit.slash && index + 1 < count
                && (units[index + 1] == CodeUnit.slash || units[index + 1] == CodeUnit.asterisk)
            {
                let end = commentEnd(units, cursor: cursor, at: index)
                tokens.add(.comment, index, end)
                index = end
            } else if CodeUnit.isDigit(unit) || unit == CodeUnit.minus {
                let end = cursor.numberEnd(from: unit == CodeUnit.minus ? index + 1 : index, limit: count)
                tokens.add(.number, index, end)
                index = max(end, index + 1)
            } else if CodeUnit.isIdentifierStart(unit) {
                let end = cursor.identifierEnd(from: index, limit: count)
                if constants.kind(of: units, index, end) != nil { tokens.add(.constant, index, end) }
                index = end
            } else {
                index += 1
            }
        }
        return tokens.tokens
    }

    static func commentEnd(_ units: [UInt16], cursor: LineCursor, at index: Int) -> Int {
        if units[index + 1] == CodeUnit.slash { return cursor.lineEnd(from: index) }
        var position = index + 2
        while position + 1 < units.count {
            if units[position] == CodeUnit.asterisk && units[position + 1] == CodeUnit.slash { return position + 2 }
            position += 1
        }
        return units.count
    }

    private static let constants = WordTable([(.constant, "true false null")])
}

enum DiffScanner {
    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        let count = units.count
        let cursor = LineCursor(units: units, end: count)
        var tokens = TokenList()
        var lineStart = 0
        while lineStart < count {
            let lineEnd = cursor.lineEnd(from: lineStart)
            if let kind = kind(of: cursor, lineStart, lineEnd) { tokens.add(kind, lineStart, lineEnd) }
            lineStart = lineEnd + 1
        }
        return tokens.tokens
    }

    private static let headerPrefixes = ["diff ", "index ", "+++ ", "--- ", "new file", "deleted file", "similarity"]
        .map { Array($0.utf16) }

    private static func kind(of cursor: LineCursor, _ start: Int, _ end: Int) -> TokenKind? {
        guard start < end else { return nil }
        for prefix in headerPrefixes where cursor.hasPrefix(prefix, at: start, limit: end) { return .keyword }
        switch cursor.units[start] {
        case CodeUnit.at: return cursor.hasPrefix(Array("@@".utf16), at: start, limit: end) ? .heading : nil
        case CodeUnit.plus, CodeUnit.greater: return .string
        case CodeUnit.minus, CodeUnit.less: return .constant
        default: return nil
        }
    }
}

enum DotenvScanner {
    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        let count = units.count
        let cursor = LineCursor(units: units, end: count)
        var tokens = TokenList()
        var lineStart = 0
        while lineStart < count {
            let lineEnd = cursor.lineEnd(from: lineStart)
            line(cursor, lineStart, lineEnd, into: &tokens)
            lineStart = lineEnd + 1
        }
        return tokens.tokens
    }

    private static func line(_ cursor: LineCursor, _ start: Int, _ end: Int, into tokens: inout TokenList) {
        let units = cursor.units
        var index = cursor.skipBlanks(from: start, to: end)
        guard index < end else { return }
        if units[index] == CodeUnit.hash {
            tokens.add(.comment, index, end)
            return
        }
        let exportEnd = cursor.identifierEnd(from: index, limit: end)
        if cursor.matchesWord("export", at: index, end: exportEnd, caseInsensitive: false)
            && exportEnd < end && CodeUnit.isBlank(units[exportEnd])
        {
            tokens.add(.keyword, index, exportEnd)
            index = cursor.skipBlanks(from: exportEnd, to: end)
        }
        var keyEnd = index
        while keyEnd < end && units[keyEnd] != CodeUnit.equals && units[keyEnd] != CodeUnit.colon { keyEnd += 1 }
        guard keyEnd < end else { return }
        tokens.add(.key, index, cursor.contentEnd(from: index, lineEnd: keyEnd))
        tokens.add(.operator, keyEnd, keyEnd + 1)
        value(cursor, cursor.skipBlanks(from: keyEnd + 1, to: end), end, into: &tokens)
    }

    static func value(_ cursor: LineCursor, _ start: Int, _ end: Int, into tokens: inout TokenList) {
        let units = cursor.units
        guard start < end else { return }
        let first = units[start]
        if first == CodeUnit.singleQuote {
            let close = cursor.quotedEnd(from: start, quote: first, limit: end, escapes: false, multiline: false)
            tokens.add(.string, start, close)
            trailingComment(cursor, close, end, into: &tokens)
            return
        }
        let quoted = first == CodeUnit.doubleQuote
        var segmentStart = start
        var index = quoted ? start + 1 : start
        while index < end {
            let unit = units[index]
            if quoted && unit == CodeUnit.backslash {
                index += 2
                continue
            }
            if quoted && unit == CodeUnit.doubleQuote {
                index += 1
                break
            }
            if !quoted && unit == CodeUnit.hash && index > start && CodeUnit.isBlank(units[index - 1]) {
                tokens.add(.string, segmentStart, cursor.contentEnd(from: segmentStart, lineEnd: index))
                tokens.add(.comment, index, end)
                return
            }
            if unit == CodeUnit.dollar, let expansionEnd = cursor.dollarExpansionEnd(at: index, limit: end) {
                tokens.add(.string, segmentStart, index)
                tokens.add(.variable, index, expansionEnd)
                segmentStart = expansionEnd
                index = expansionEnd
                continue
            }
            index += 1
        }
        let valueEnd = quoted ? min(index, end) : cursor.contentEnd(from: segmentStart, lineEnd: end)
        tokens.add(.string, segmentStart, valueEnd)
        if quoted { trailingComment(cursor, valueEnd, end, into: &tokens) }
    }

    private static func trailingComment(_ cursor: LineCursor, _ start: Int, _ end: Int, into tokens: inout TokenList) {
        let index = cursor.skipBlanks(from: start, to: end)
        if index < end && cursor.units[index] == CodeUnit.hash { tokens.add(.comment, index, end) }
    }
}
