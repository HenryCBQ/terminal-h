import Foundation

struct CSSScanner {
    private enum Mode {
        case selector
        case property
        case value
    }

    private let units: [UInt16]
    private let cursor: LineCursor
    private var tokens = TokenList()
    private var depth = 0
    private var mode = Mode.selector
    private var atStatementStart = true

    private init(units: [UInt16]) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
    }

    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        var scanner = CSSScanner(units: units)
        scanner.run()
        return scanner.tokens.tokens
    }

    private func isNameStart(_ unit: UInt16) -> Bool {
        CodeUnit.isIdentifierStart(unit) || unit == CodeUnit.minus
    }

    private func nameEnd(from start: Int) -> Int {
        var index = start
        while index < units.count && (CodeUnit.isIdentifierPart(units[index]) || units[index] == CodeUnit.minus) {
            index += 1
        }
        return index
    }

    private mutating func run() {
        let count = units.count
        var index = 0
        while index < count {
            let unit = units[index]
            if CodeUnit.isWhitespace(unit) {
                index += 1
                continue
            }
            if unit == CodeUnit.slash && index + 1 < count && units[index + 1] == CodeUnit.asterisk {
                let end = JSONScanner.commentEnd(units, cursor: cursor, at: index)
                tokens.add(.comment, index, end)
                index = end
                continue
            }
            if unit == CodeUnit.slash && index + 1 < count && units[index + 1] == CodeUnit.slash
                && (index == 0 || CodeUnit.isWhitespace(units[index - 1]))
            {
                let end = cursor.lineEnd(from: index)
                tokens.add(.comment, index, end)
                index = end
                continue
            }
            if atStatementStart {
                atStatementStart = false
                mode = depth > 0 && isDeclaration(from: index) ? .property : .selector
            }
            index = structural(at: index) ?? token(at: index)
        }
    }

    private mutating func structural(at index: Int) -> Int? {
        switch units[index] {
        case CodeUnit.openBrace:
            depth += 1
        case CodeUnit.closeBrace:
            depth = max(0, depth - 1)
        case CodeUnit.semicolon:
            break
        case CodeUnit.colon where mode == .property:
            mode = .value
            return index + 1
        default:
            return nil
        }
        atStatementStart = true
        return index + 1
    }

    private func isDeclaration(from start: Int) -> Bool {
        var index = start
        while index < units.count {
            switch units[index] {
            case CodeUnit.openBrace: return false
            case CodeUnit.semicolon, CodeUnit.closeBrace: return true
            case CodeUnit.doubleQuote, CodeUnit.singleQuote:
                index = cursor.quotedEnd(
                    from: index, quote: units[index], limit: units.count, escapes: true, multiline: false)
            default: index += 1
            }
        }
        return true
    }

    private mutating func token(at index: Int) -> Int {
        let count = units.count
        let unit = units[index]
        if unit == CodeUnit.doubleQuote || unit == CodeUnit.singleQuote {
            let end = cursor.quotedEnd(from: index, quote: unit, limit: count, escapes: true, multiline: false)
            tokens.add(.string, index, end)
            return end
        }
        if unit == CodeUnit.at && index + 1 < count && isNameStart(units[index + 1]) {
            let end = nameEnd(from: index + 1)
            tokens.add(.keyword, index, end)
            return end
        }
        if unit == CodeUnit.dollar && index + 1 < count && isNameStart(units[index + 1]) {
            let end = nameEnd(from: index + 1)
            tokens.add(.variable, index, end)
            if mode == .selector && end < count && units[end] == CodeUnit.colon { mode = .value }
            return end
        }
        if unit == CodeUnit.bang && index + 1 < count && CodeUnit.isLetter(units[index + 1]) {
            let end = nameEnd(from: index + 1)
            tokens.add(.keyword, index, end)
            return end
        }
        switch mode {
        case .selector: return selectorToken(at: index)
        case .property: return propertyToken(at: index)
        case .value: return valueToken(at: index)
        }
    }

    private mutating func selectorToken(at index: Int) -> Int {
        let count = units.count
        let unit = units[index]
        if (unit == CodeUnit.dot || unit == CodeUnit.hash) && index + 1 < count && isNameStart(units[index + 1]) {
            let end = nameEnd(from: index + 1)
            tokens.add(unit == CodeUnit.dot ? .type : .constant, index, end)
            return end
        }
        if unit == CodeUnit.colon {
            var start = index + 1
            if start < count && units[start] == CodeUnit.colon { start += 1 }
            let end = nameEnd(from: start)
            tokens.add(.attribute, index, end)
            return end
        }
        if unit == CodeUnit.openBracket {
            let nameStart = index + 1
            let end = nameEnd(from: nameStart)
            tokens.add(.attribute, nameStart, end)
            return max(end, index + 1)
        }
        if unit == CodeUnit.ampersand || unit == CodeUnit.greater || unit == CodeUnit.plus || unit == CodeUnit.tilde {
            tokens.add(.operator, index, index + 1)
            return index + 1
        }
        if isNameStart(unit) {
            let end = nameEnd(from: index)
            tokens.add(.tag, index, end)
            return end
        }
        return index + 1
    }

    private mutating func propertyToken(at index: Int) -> Int {
        guard isNameStart(units[index]) else { return index + 1 }
        let end = nameEnd(from: index)
        tokens.add(.property, index, end)
        return end
    }

    private mutating func valueToken(at index: Int) -> Int {
        let count = units.count
        let unit = units[index]
        if unit == CodeUnit.hash {
            let end = cursor.identifierEnd(from: index + 1, limit: count)
            tokens.add(.number, index, end)
            return max(end, index + 1)
        }
        let startsNumber =
            CodeUnit.isDigit(unit)
            || ((unit == CodeUnit.dot || unit == CodeUnit.minus || unit == CodeUnit.plus) && index + 1 < count
                && CodeUnit.isDigit(units[index + 1]))
        if startsNumber {
            var end = index + 1
            while end < count && (CodeUnit.isIdentifierPart(units[end]) || units[end] == CodeUnit.dot) { end += 1 }
            if end < count && units[end] == CodeUnit.percent { end += 1 }
            tokens.add(.number, index, end)
            return end
        }
        if isNameStart(unit) {
            let end = nameEnd(from: index)
            if end < count && units[end] == CodeUnit.openParen {
                tokens.add(.function, index, end)
                if cursor.matchesWord("url", at: index, end: end, caseInsensitive: true) {
                    let close = cursor.balancedEnd(
                        from: end, open: CodeUnit.openParen, close: CodeUnit.closeParen, limit: count)
                    tokens.add(.string, end + 1, max(end + 1, close - 1))
                    return close
                }
            } else {
                tokens.add(.constant, index, end)
            }
            return end
        }
        return index + 1
    }
}
