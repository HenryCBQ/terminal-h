import Foundation

struct CodeScanner {
    private static let characterLiteralLimit = 12
    private static let tripleQuoteLength = 3

    let grammar: CodeGrammar
    let units: [UInt16]
    private let cursor: LineCursor
    private var tokens = TokenList()

    init(grammar: CodeGrammar, units: [UInt16]) {
        self.grammar = grammar
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
    }

    static func tokens(_ units: [UInt16], grammar: CodeGrammar) -> [SyntaxToken] {
        var scanner = CodeScanner(grammar: grammar, units: units)
        scanner.run()
        return scanner.tokens.tokens
    }

    private mutating func run() {
        let count = units.count
        var index = 0
        var lineStart = 0
        while index < count {
            let unit = units[index]
            if unit == CodeUnit.newline {
                index += 1
                lineStart = index
                continue
            }
            if CodeUnit.isWhitespace(unit) {
                index += 1
                continue
            }
            if let end = comment(at: index) {
                tokens.add(.comment, index, end)
                index = end
                continue
            }
            if let end = directive(at: index, lineStart: lineStart) {
                index = end
                continue
            }
            if let rule = quoteRule(for: unit) {
                index = string(at: index, rule: rule)
                continue
            }
            if CodeUnit.isDigit(unit) {
                let end = cursor.numberEnd(from: index, limit: count)
                if index == 0 || !CodeUnit.isIdentifierPart(units[index - 1]) {
                    tokens.add(.number, index, end)
                }
                index = end
                continue
            }
            if CodeUnit.isIdentifierStart(unit) {
                index = identifier(at: index)
                continue
            }
            if let end = prefixed(at: index) {
                index = end
                continue
            }
            if Self.isOperator(unit) {
                index = operatorRun(at: index)
                continue
            }
            index += 1
        }
    }

    private func comment(at index: Int) -> Int? {
        let unit = units[index]
        let open = grammar.blockCommentOpen
        if !open.isEmpty && unit == open[0] && cursor.hasPrefix(open, at: index, limit: units.count) {
            return blockCommentEnd(from: index + open.count)
        }
        for marker in grammar.lineComments where unit == marker[0] {
            if cursor.hasPrefix(marker, at: index, limit: units.count) {
                return cursor.lineEnd(from: index)
            }
        }
        return nil
    }

    private func blockCommentEnd(from start: Int) -> Int {
        let close = grammar.blockCommentClose
        var index = start
        while index < units.count {
            if units[index] == close[0] && cursor.hasPrefix(close, at: index, limit: units.count) {
                return index + close.count
            }
            index += 1
        }
        return units.count
    }

    private func quoteRule(for unit: UInt16) -> QuoteRule? {
        for rule in grammar.quotes where rule.delimiter == unit { return rule }
        return nil
    }

    private mutating func string(at index: Int, rule: QuoteRule) -> Int {
        let count = units.count
        let quote = rule.delimiter
        if grammar.tripleQuotes && index + 2 < count && units[index + 1] == quote && units[index + 2] == quote {
            let end = tripleQuotedEnd(from: index + Self.tripleQuoteLength, quote: quote)
            tokens.add(.string, index, end)
            return end
        }
        if rule.interpolation { return template(at: index) }
        if rule.characterLiteral {
            guard let end = characterLiteralEnd(at: index, quote: quote) else { return index + 1 }
            tokens.add(.string, index, end)
            return end
        }
        var end = cursor.quotedEnd(
            from: index, quote: quote, limit: count, escapes: rule.escapes, multiline: rule.multiline)
        while rule.doubledEscape && end < count && units[end - 1] == quote && units[end] == quote {
            end = cursor.quotedEnd(
                from: end, quote: quote, limit: count, escapes: rule.escapes, multiline: rule.multiline)
        }
        tokens.add(.string, index, end)
        return end
    }

    private func characterLiteralEnd(at index: Int, quote: UInt16) -> Int? {
        let count = units.count
        let contentStart = index + 1
        guard contentStart < count else { return nil }
        let first = units[contentStart]
        if first == CodeUnit.backslash {
            let end = cursor.quotedEnd(from: index, quote: quote, limit: count, escapes: true, multiline: false)
            guard end - index <= Self.characterLiteralLimit, units[end - 1] == quote else { return nil }
            return end
        }
        guard first != quote && first != CodeUnit.newline else { return nil }
        let close = contentStart + (UTF16.isLeadSurrogate(first) ? 2 : 1)
        guard close < count && units[close] == quote else { return nil }
        return close + 1
    }

    private func tripleQuotedEnd(from start: Int, quote: UInt16) -> Int {
        let count = units.count
        var index = start
        while index < count {
            let unit = units[index]
            if unit == CodeUnit.backslash {
                index += 2
                continue
            }
            if unit == quote && index + 2 < count && units[index + 1] == quote && units[index + 2] == quote {
                return index + Self.tripleQuoteLength
            }
            index += 1
        }
        return count
    }

    private mutating func template(at index: Int) -> Int {
        let count = units.count
        var segmentStart = index
        var position = index + 1
        while position < count {
            let unit = units[position]
            if unit == CodeUnit.backslash {
                position += 2
                continue
            }
            if unit == CodeUnit.backtick {
                position += 1
                tokens.add(.string, segmentStart, position)
                return position
            }
            if unit == CodeUnit.dollar && position + 1 < count && units[position + 1] == CodeUnit.openBrace {
                tokens.add(.string, segmentStart, position)
                let end = cursor.balancedEnd(
                    from: position + 1, open: CodeUnit.openBrace, close: CodeUnit.closeBrace, limit: count)
                tokens.add(.variable, position, end)
                segmentStart = end
                position = end
                continue
            }
            position += 1
        }
        tokens.add(.string, segmentStart, count)
        return count
    }

    private mutating func identifier(at index: Int) -> Int {
        let count = units.count
        let end = cursor.identifierEnd(from: index, limit: count)
        if let kind = grammar.words.kind(of: units, index, end) {
            tokens.add(kind, index, end)
            return end
        }
        let next: UInt16 = end < count ? units[end] : 0
        if next == CodeUnit.openParen {
            tokens.add(.function, index, end)
        } else if grammar.bangMacros && next == CodeUnit.bang && (end + 1 >= count || units[end + 1] != CodeUnit.equals)
        {
            tokens.add(.function, index, end + 1)
            return end + 1
        } else if grammar.properties && isMemberAccess(before: index) {
            tokens.add(.property, index, end)
        } else if grammar.capitalizedTypes && CodeUnit.isUpper(units[index]) {
            tokens.add(isAllCaps(index, end) ? .constant : .type, index, end)
        }
        return end
    }

    private func isMemberAccess(before index: Int) -> Bool {
        guard index > 0 && units[index - 1] == CodeUnit.dot else { return false }
        return index < 2 || units[index - 2] != CodeUnit.dot
    }

    private func isAllCaps(_ start: Int, _ end: Int) -> Bool {
        guard end - start > 1 else { return false }
        for index in start..<end where CodeUnit.isLower(units[index]) { return false }
        return true
    }

    private mutating func prefixed(at index: Int) -> Int? {
        let count = units.count
        let unit = units[index]
        guard index + 1 < count else { return nil }
        let next = units[index + 1]
        if unit == CodeUnit.at && grammar.atAttributes && CodeUnit.isIdentifierStart(next) {
            var end = cursor.identifierEnd(from: index + 1, limit: count)
            while end + 1 < count && units[end] == CodeUnit.dot && CodeUnit.isIdentifierStart(units[end + 1]) {
                end = cursor.identifierEnd(from: end + 1, limit: count)
            }
            tokens.add(.attribute, index, end)
            return end
        }
        if unit == CodeUnit.at && grammar.atVariables {
            let nameStart = next == CodeUnit.at ? index + 2 : index + 1
            guard nameStart < count && CodeUnit.isIdentifierStart(units[nameStart]) else { return nil }
            let end = cursor.identifierEnd(from: nameStart, limit: count)
            tokens.add(.variable, index, end)
            return end
        }
        if unit == CodeUnit.dollar {
            switch grammar.dollar {
            case .none:
                return nil
            case .prefixedIdentifier:
                guard CodeUnit.isIdentifierStart(next) else { return nil }
                let end = cursor.identifierEnd(from: index + 1, limit: count)
                tokens.add(.variable, index, end)
                return end
            case .shell:
                guard let end = cursor.dollarExpansionEnd(at: index, limit: count) else { return nil }
                tokens.add(.variable, index, end)
                return end
            }
        }
        return nil
    }

    private mutating func directive(at index: Int, lineStart: Int) -> Int? {
        guard units[index] == CodeUnit.hash else { return nil }
        let count = units.count
        switch grammar.directives {
        case .none:
            return nil
        case .preprocessor:
            guard cursor.isLineStartBefore(index, lineStart: lineStart) else { return nil }
            let nameStart = cursor.skipBlanks(from: index + 1, to: count)
            let end = cursor.identifierEnd(from: nameStart, limit: count)
            tokens.add(.keyword, index, end)
            guard cursor.matchesWord("include", at: nameStart, end: end, caseInsensitive: false) else { return end }
            let pathStart = cursor.skipBlanks(from: end, to: count)
            if pathStart < count && units[pathStart] == CodeUnit.less {
                let pathEnd = cursor.quotedEnd(
                    from: pathStart, quote: CodeUnit.greater, limit: count, escapes: false, multiline: false)
                tokens.add(.string, pathStart, pathEnd)
                return pathEnd
            }
            return pathStart
        case .hashWord:
            guard index + 1 < count && CodeUnit.isIdentifierStart(units[index + 1]) else { return nil }
            let end = cursor.identifierEnd(from: index + 1, limit: count)
            tokens.add(.keyword, index, end)
            return end
        case .bracketAttribute:
            var start = index + 1
            if start < count && units[start] == CodeUnit.bang { start += 1 }
            guard start < count && units[start] == CodeUnit.openBracket else { return nil }
            let end = cursor.balancedEnd(
                from: start, open: CodeUnit.openBracket, close: CodeUnit.closeBracket, limit: count)
            tokens.add(.attribute, index, end)
            return end
        }
    }

    private mutating func operatorRun(at index: Int) -> Int {
        var end = index
        while end < units.count && Self.isOperator(units[end]) {
            if end > index && comment(at: end) != nil { break }
            end += 1
        }
        tokens.add(.operator, index, end)
        return end
    }

    @inline(__always) private static func isOperator(_ unit: UInt16) -> Bool {
        switch unit {
        case CodeUnit.plus, CodeUnit.minus, CodeUnit.asterisk, CodeUnit.slash, CodeUnit.percent, CodeUnit.equals,
            CodeUnit.less, CodeUnit.greater, CodeUnit.bang, CodeUnit.ampersand, CodeUnit.pipe, CodeUnit.caret,
            CodeUnit.tilde, CodeUnit.question:
            return true
        default:
            return false
        }
    }
}

extension LineCursor {
    func balancedEnd(from openIndex: Int, open: UInt16, close: UInt16, limit: Int) -> Int {
        var depth = 0
        var index = openIndex
        while index < limit {
            let unit = units[index]
            if unit == CodeUnit.backslash {
                index += 2
                continue
            }
            if unit == open {
                depth += 1
            } else if unit == close {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return limit
    }

    func dollarExpansionEnd(at index: Int, limit: Int) -> Int? {
        guard index + 1 < limit else { return nil }
        let next = units[index + 1]
        if next == CodeUnit.openBrace {
            return balancedEnd(from: index + 1, open: CodeUnit.openBrace, close: CodeUnit.closeBrace, limit: limit)
        }
        if next == CodeUnit.openParen {
            return balancedEnd(from: index + 1, open: CodeUnit.openParen, close: CodeUnit.closeParen, limit: limit)
        }
        if CodeUnit.isIdentifierStart(next) {
            return identifierEnd(from: index + 1, limit: limit)
        }
        if CodeUnit.isDigit(next) || Self.isSpecialParameter(next) {
            return index + 2
        }
        return nil
    }

    static func isSpecialParameter(_ unit: UInt16) -> Bool {
        switch unit {
        case CodeUnit.at, CodeUnit.asterisk, CodeUnit.hash, CodeUnit.question, CodeUnit.dollar, CodeUnit.bang,
            CodeUnit.minus, CodeUnit.less, CodeUnit.caret, CodeUnit.percent:
            return true
        default:
            return false
        }
    }
}
