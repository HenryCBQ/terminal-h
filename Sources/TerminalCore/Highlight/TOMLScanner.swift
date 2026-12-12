import Foundation

struct TOMLScanner {
    private static let constants = WordTable([(.constant, "true false inf nan yes no on off")])
    private static let tripleQuoteLength = 3

    private let units: [UInt16]
    private let cursor: LineCursor
    private let isINI: Bool
    private var tokens = TokenList()

    private init(units: [UInt16], isINI: Bool) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
        self.isINI = isINI
    }

    static func tokens(_ units: [UInt16], isINI: Bool) -> [SyntaxToken] {
        var scanner = TOMLScanner(units: units, isINI: isINI)
        var lineStart = 0
        while lineStart < units.count {
            lineStart = scanner.line(from: lineStart) + 1
        }
        return scanner.tokens.tokens
    }

    private func isCommentStart(_ unit: UInt16) -> Bool {
        unit == CodeUnit.hash || (isINI && unit == CodeUnit.semicolon)
    }

    private mutating func line(from start: Int) -> Int {
        let end = cursor.lineEnd(from: start)
        let contentStart = cursor.skipBlanks(from: start, to: end)
        let contentEnd = cursor.contentEnd(from: contentStart, lineEnd: end)
        guard contentStart < contentEnd else { return end }
        let first = units[contentStart]
        if isCommentStart(first) {
            tokens.add(.comment, contentStart, contentEnd)
            return end
        }
        if first == CodeUnit.openBracket {
            var close = contentStart
            while close < contentEnd && !isCommentStart(units[close]) { close += 1 }
            let headingEnd = cursor.contentEnd(from: contentStart, lineEnd: close)
            tokens.add(.heading, contentStart, headingEnd)
            if close < contentEnd { tokens.add(.comment, close, contentEnd) }
            return end
        }
        guard let separator = separatorIndex(from: contentStart, end: contentEnd) else { return end }
        tokens.add(.key, contentStart, cursor.contentEnd(from: contentStart, lineEnd: separator))
        tokens.add(.operator, separator, separator + 1)
        let valueStart = cursor.skipBlanks(from: separator + 1, to: contentEnd)
        if isINI {
            iniValue(from: valueStart, end: contentEnd)
            return end
        }
        return tomlValue(from: valueStart)
    }

    private func separatorIndex(from start: Int, end: Int) -> Int? {
        var index = start
        while index < end {
            let unit = units[index]
            if unit == CodeUnit.equals || (isINI && unit == CodeUnit.colon) { return index }
            if unit == CodeUnit.doubleQuote || unit == CodeUnit.singleQuote {
                index = cursor.quotedEnd(from: index, quote: unit, limit: end, escapes: false, multiline: false)
                continue
            }
            index += 1
        }
        return nil
    }

    private mutating func iniValue(from start: Int, end: Int) {
        guard start < end else { return }
        var valueEnd = end
        var index = start
        while index < end {
            if isCommentStart(units[index]) && index > start && CodeUnit.isBlank(units[index - 1]) {
                valueEnd = cursor.contentEnd(from: start, lineEnd: index)
                tokens.add(.comment, index, end)
                break
            }
            index += 1
        }
        tokens.add(scalarKind(start, valueEnd), start, valueEnd)
    }

    private func scalarKind(_ start: Int, _ end: Int) -> TokenKind {
        if Self.constants.kind(of: units, start, end) != nil { return .constant }
        var numberStart = start
        if units[start] == CodeUnit.minus || units[start] == CodeUnit.plus { numberStart += 1 }
        if numberStart < end && CodeUnit.isDigit(units[numberStart])
            && cursor.numberEnd(from: numberStart, limit: end) == end
        {
            return .number
        }
        return .string
    }

    private mutating func tomlValue(from start: Int) -> Int {
        let count = units.count
        var depth = 0
        var index = start
        while index < count {
            let unit = units[index]
            switch unit {
            case CodeUnit.newline:
                if depth == 0 { return index }
                index += 1
            case CodeUnit.hash:
                let end = cursor.lineEnd(from: index)
                tokens.add(.comment, index, end)
                index = end
            case CodeUnit.doubleQuote, CodeUnit.singleQuote:
                let end = stringEnd(at: index, quote: unit)
                tokens.add(.string, index, end)
                index = end
            case CodeUnit.openBracket, CodeUnit.openBrace:
                depth += 1
                index += 1
            case CodeUnit.closeBracket, CodeUnit.closeBrace:
                depth = max(0, depth - 1)
                index += 1
            case CodeUnit.plus, CodeUnit.minus, CodeUnit.zero...CodeUnit.nine:
                let end = literalEnd(from: index)
                tokens.add(CodeUnit.isIdentifierStart(units[end - 1]) ? scalarKind(index, end) : .number, index, end)
                index = end
            default:
                guard CodeUnit.isIdentifierStart(unit) else {
                    index += 1
                    continue
                }
                index = bareWord(at: index)
            }
        }
        return count
    }

    private mutating func bareWord(at start: Int) -> Int {
        let end = literalEnd(from: start)
        let next = cursor.skipBlanks(from: end, to: units.count)
        if next < units.count && units[next] == CodeUnit.equals {
            tokens.add(.key, start, end)
        } else if Self.constants.kind(of: units, start, end) != nil {
            tokens.add(.constant, start, end)
        }
        return end
    }

    private func literalEnd(from start: Int) -> Int {
        var index = start
        while index < units.count {
            switch units[index] {
            case CodeUnit.space, CodeUnit.tab, CodeUnit.newline, CodeUnit.carriageReturn, CodeUnit.comma,
                CodeUnit.closeBracket, CodeUnit.closeBrace, CodeUnit.hash, CodeUnit.equals:
                return index
            default:
                index += 1
            }
        }
        return index
    }

    private func stringEnd(at index: Int, quote: UInt16) -> Int {
        let count = units.count
        let escapes = quote == CodeUnit.doubleQuote
        guard index + 2 < count && units[index + 1] == quote && units[index + 2] == quote else {
            return cursor.quotedEnd(from: index, quote: quote, limit: count, escapes: escapes, multiline: false)
        }
        var position = index + Self.tripleQuoteLength
        while position < count {
            if escapes && units[position] == CodeUnit.backslash {
                position += 2
                continue
            }
            if units[position] == quote && position + 2 < count && units[position + 1] == quote
                && units[position + 2] == quote
            {
                return position + Self.tripleQuoteLength
            }
            position += 1
        }
        return count
    }
}
