import Foundation

struct YAMLScanner {
    private static let constants = WordTable([
        (.constant, "true false null yes no on off True False TRUE FALSE Null NULL Yes No YES NO On Off ~")
    ])
    private static let documentMarkers = [Array("---".utf16), Array("...".utf16)]

    private let units: [UInt16]
    private let cursor: LineCursor
    private var tokens = TokenList()
    private var blockScalarParentIndent: Int?

    private init(units: [UInt16]) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
    }

    static func tokens(_ units: [UInt16]) -> [SyntaxToken] {
        var scanner = YAMLScanner(units: units)
        var lineStart = 0
        while lineStart < units.count {
            let lineEnd = scanner.cursor.lineEnd(from: lineStart)
            scanner.line(lineStart, lineEnd)
            lineStart = lineEnd + 1
        }
        return scanner.tokens.tokens
    }

    private mutating func line(_ start: Int, _ end: Int) {
        let contentStart = cursor.skipBlanks(from: start, to: end)
        let contentEnd = cursor.contentEnd(from: contentStart, lineEnd: end)
        guard contentStart < contentEnd else { return }
        let indent = contentStart - start
        if let parent = blockScalarParentIndent {
            if indent > parent {
                tokens.add(.string, contentStart, contentEnd)
                return
            }
            blockScalarParentIndent = nil
        }
        if units[contentStart] == CodeUnit.hash {
            tokens.add(.comment, contentStart, contentEnd)
            return
        }
        var index = contentStart
        for marker in Self.documentMarkers where cursor.hasPrefix(marker, at: index, limit: contentEnd) {
            let markerEnd = index + marker.count
            if markerEnd == contentEnd || CodeUnit.isBlank(units[markerEnd]) {
                tokens.add(.punctuation, index, markerEnd)
                index = cursor.skipBlanks(from: markerEnd, to: contentEnd)
            }
        }
        while index < contentEnd && units[index] == CodeUnit.minus
            && (index + 1 == contentEnd || CodeUnit.isBlank(units[index + 1]))
        {
            tokens.add(.punctuation, index, index + 1)
            index = cursor.skipBlanks(from: index + 1, to: contentEnd)
        }
        var scalarParent = indent
        if let colon = keyColon(from: index, end: contentEnd) {
            scalarParent = index - start
            tokens.add(.key, index, cursor.contentEnd(from: index, lineEnd: colon))
            index = colon + 1
        }
        if value(from: index, end: contentEnd) { blockScalarParentIndent = scalarParent }
    }

    private func keyColon(from start: Int, end: Int) -> Int? {
        guard start < end else { return nil }
        let first = units[start]
        if first == CodeUnit.doubleQuote || first == CodeUnit.singleQuote {
            let close = cursor.quotedEnd(
                from: start, quote: first, limit: end, escapes: first == CodeUnit.doubleQuote, multiline: false)
            let colon = cursor.skipBlanks(from: close, to: end)
            return isMappingColon(colon, end: end) ? colon : nil
        }
        if first == CodeUnit.openBracket || first == CodeUnit.openBrace || first == CodeUnit.hash { return nil }
        var index = start
        while index < end {
            let unit = units[index]
            if isMappingColon(index, end: end) { return index }
            if unit == CodeUnit.hash && CodeUnit.isBlank(units[index - 1]) { return nil }
            index += 1
        }
        return nil
    }

    private func isMappingColon(_ index: Int, end: Int) -> Bool {
        index < end && units[index] == CodeUnit.colon && (index + 1 == end || CodeUnit.isBlank(units[index + 1]))
    }

    private mutating func value(from start: Int, end: Int) -> Bool {
        var index = cursor.skipBlanks(from: start, to: end)
        var flowDepth = 0
        while index < end {
            let unit = units[index]
            switch unit {
            case CodeUnit.space, CodeUnit.tab, CodeUnit.comma:
                index += 1
            case CodeUnit.hash where index == start || CodeUnit.isBlank(units[index - 1]):
                tokens.add(.comment, index, end)
                return false
            case CodeUnit.ampersand, CodeUnit.asterisk:
                let wordEnd = plainWordEnd(from: index, end: end)
                tokens.add(.variable, index, wordEnd)
                index = wordEnd
            case CodeUnit.bang:
                let wordEnd = plainWordEnd(from: index, end: end)
                tokens.add(.attribute, index, wordEnd)
                index = wordEnd
            case CodeUnit.doubleQuote, CodeUnit.singleQuote:
                var close = cursor.quotedEnd(
                    from: index, quote: unit, limit: end, escapes: unit == CodeUnit.doubleQuote, multiline: false)
                while unit == CodeUnit.singleQuote && close < end && units[close] == unit {
                    close = cursor.quotedEnd(from: close, quote: unit, limit: end, escapes: false, multiline: false)
                }
                tokens.add(isMappingColon(close, end: end) ? .key : .string, index, close)
                index = close
            case CodeUnit.pipe where flowDepth == 0 && isBlockScalarHeader(index, end: end),
                CodeUnit.greater where flowDepth == 0 && isBlockScalarHeader(index, end: end):
                tokens.add(.operator, index, index + 1)
                let comment = cursor.skipBlanks(from: plainWordEnd(from: index, end: end), to: end)
                if comment < end { tokens.add(.comment, comment, end) }
                return true
            case CodeUnit.openBracket, CodeUnit.openBrace:
                flowDepth += 1
                index += 1
            case CodeUnit.closeBracket, CodeUnit.closeBrace:
                flowDepth = max(0, flowDepth - 1)
                index += 1
            default:
                index = plainScalar(from: index, end: end, inFlow: flowDepth > 0)
            }
        }
        return false
    }

    private func isBlockScalarHeader(_ index: Int, end: Int) -> Bool {
        var position = index + 1
        while position < end
            && (units[position] == CodeUnit.plus || units[position] == CodeUnit.minus
                || CodeUnit.isDigit(units[position]))
        {
            position += 1
        }
        position = cursor.skipBlanks(from: position, to: end)
        return position == end || units[position] == CodeUnit.hash
    }

    private func plainWordEnd(from index: Int, end: Int) -> Int {
        var position = index
        while position < end && !CodeUnit.isBlank(units[position]) && units[position] != CodeUnit.comma
            && units[position] != CodeUnit.closeBracket && units[position] != CodeUnit.closeBrace
        {
            position += 1
        }
        return position
    }

    private mutating func plainScalar(from start: Int, end: Int, inFlow: Bool) -> Int {
        var index = start
        while index < end {
            let unit = units[index]
            if inFlow && (unit == CodeUnit.comma || unit == CodeUnit.closeBracket || unit == CodeUnit.closeBrace) {
                break
            }
            if unit == CodeUnit.hash && CodeUnit.isBlank(units[index - 1]) { break }
            if inFlow && isMappingColon(index, end: end) {
                tokens.add(.key, start, cursor.contentEnd(from: start, lineEnd: index))
                return index + 1
            }
            index += 1
        }
        let scalarEnd = cursor.contentEnd(from: start, lineEnd: index)
        tokens.add(classify(start, scalarEnd), start, scalarEnd)
        return index
    }

    private func classify(_ start: Int, _ end: Int) -> TokenKind {
        if Self.constants.kind(of: units, start, end) != nil { return .constant }
        var numberStart = start
        if units[start] == CodeUnit.minus || units[start] == CodeUnit.plus { numberStart += 1 }
        if numberStart < end && (CodeUnit.isDigit(units[numberStart]) || units[numberStart] == CodeUnit.dot)
            && cursor.numberEnd(from: numberStart, limit: end) == end
        {
            return .number
        }
        return .string
    }
}
