import Foundation

enum CodeUnit {
    static let tab: UInt16 = 0x09
    static let newline: UInt16 = 0x0A
    static let carriageReturn: UInt16 = 0x0D
    static let space: UInt16 = 0x20
    static let bang: UInt16 = 0x21
    static let doubleQuote: UInt16 = 0x22
    static let hash: UInt16 = 0x23
    static let dollar: UInt16 = 0x24
    static let percent: UInt16 = 0x25
    static let ampersand: UInt16 = 0x26
    static let singleQuote: UInt16 = 0x27
    static let openParen: UInt16 = 0x28
    static let closeParen: UInt16 = 0x29
    static let asterisk: UInt16 = 0x2A
    static let plus: UInt16 = 0x2B
    static let comma: UInt16 = 0x2C
    static let minus: UInt16 = 0x2D
    static let dot: UInt16 = 0x2E
    static let slash: UInt16 = 0x2F
    static let zero: UInt16 = 0x30
    static let nine: UInt16 = 0x39
    static let colon: UInt16 = 0x3A
    static let semicolon: UInt16 = 0x3B
    static let less: UInt16 = 0x3C
    static let equals: UInt16 = 0x3D
    static let greater: UInt16 = 0x3E
    static let question: UInt16 = 0x3F
    static let at: UInt16 = 0x40
    static let upperA: UInt16 = 0x41
    static let upperE: UInt16 = 0x45
    static let upperF: UInt16 = 0x46
    static let upperP: UInt16 = 0x50
    static let upperX: UInt16 = 0x58
    static let upperZ: UInt16 = 0x5A
    static let openBracket: UInt16 = 0x5B
    static let backslash: UInt16 = 0x5C
    static let closeBracket: UInt16 = 0x5D
    static let caret: UInt16 = 0x5E
    static let underscore: UInt16 = 0x5F
    static let backtick: UInt16 = 0x60
    static let lowerA: UInt16 = 0x61
    static let lowerB: UInt16 = 0x62
    static let lowerE: UInt16 = 0x65
    static let lowerF: UInt16 = 0x66
    static let lowerN: UInt16 = 0x6E
    static let lowerO: UInt16 = 0x6F
    static let lowerP: UInt16 = 0x70
    static let lowerX: UInt16 = 0x78
    static let lowerZ: UInt16 = 0x7A
    static let openBrace: UInt16 = 0x7B
    static let pipe: UInt16 = 0x7C
    static let closeBrace: UInt16 = 0x7D
    static let tilde: UInt16 = 0x7E
    static let firstNonASCII: UInt16 = 0x80
    static let caseBit: UInt16 = 0x20

    @inline(__always) static func isDigit(_ unit: UInt16) -> Bool {
        unit >= zero && unit <= nine
    }

    @inline(__always) static func isUpper(_ unit: UInt16) -> Bool {
        unit >= upperA && unit <= upperZ
    }

    @inline(__always) static func isLower(_ unit: UInt16) -> Bool {
        unit >= lowerA && unit <= lowerZ
    }

    @inline(__always) static func isLetter(_ unit: UInt16) -> Bool {
        isLower(unit) || isUpper(unit)
    }

    @inline(__always) static func isIdentifierStart(_ unit: UInt16) -> Bool {
        isLetter(unit) || unit == underscore || unit >= firstNonASCII
    }

    @inline(__always) static func isIdentifierPart(_ unit: UInt16) -> Bool {
        isIdentifierStart(unit) || isDigit(unit)
    }

    @inline(__always) static func isHexDigit(_ unit: UInt16) -> Bool {
        isDigit(unit) || (unit >= lowerA && unit <= lowerF) || (unit >= upperA && unit <= upperF)
    }

    @inline(__always) static func isBlank(_ unit: UInt16) -> Bool {
        unit == space || unit == tab
    }

    @inline(__always) static func isWhitespace(_ unit: UInt16) -> Bool {
        unit == space || unit == tab || unit == newline || unit == carriageReturn
    }

    @inline(__always) static func lowercased(_ unit: UInt16) -> UInt16 {
        isUpper(unit) ? unit | caseBit : unit
    }

    static func units(_ text: String) -> [UInt16] {
        Array(text.utf16)
    }
}

struct TokenList {
    private(set) var tokens: [SyntaxToken] = []

    mutating func add(_ kind: TokenKind, _ start: Int, _ end: Int) {
        guard end > start else { return }
        if let last = tokens.last, last.range.upperBound > start { return }
        tokens.append(SyntaxToken(kind: kind, range: start..<end))
    }

    mutating func append(contentsOf other: [SyntaxToken], offset: Int) {
        for token in other {
            add(token.kind, token.range.lowerBound + offset, token.range.upperBound + offset)
        }
    }
}

struct LineCursor {
    let units: [UInt16]
    let end: Int

    func lineEnd(from index: Int) -> Int {
        var cursor = index
        while cursor < end && units[cursor] != CodeUnit.newline { cursor += 1 }
        return cursor
    }

    func contentEnd(from index: Int, lineEnd: Int) -> Int {
        var cursor = lineEnd
        while cursor > index && CodeUnit.isWhitespace(units[cursor - 1]) { cursor -= 1 }
        return cursor
    }

    func skipBlanks(from index: Int, to limit: Int) -> Int {
        var cursor = index
        while cursor < limit && CodeUnit.isBlank(units[cursor]) { cursor += 1 }
        return cursor
    }

    func hasPrefix(_ prefix: [UInt16], at index: Int, limit: Int) -> Bool {
        guard index + prefix.count <= limit else { return false }
        for offset in 0..<prefix.count where units[index + offset] != prefix[offset] { return false }
        return true
    }

    func identifierEnd(from index: Int, limit: Int) -> Int {
        var cursor = index
        while cursor < limit && CodeUnit.isIdentifierPart(units[cursor]) { cursor += 1 }
        return cursor
    }

    func numberEnd(from index: Int, limit: Int) -> Int {
        var cursor = index
        var isHex = false
        if cursor + 1 < limit && units[cursor] == CodeUnit.zero
            && (units[cursor + 1] | CodeUnit.caseBit) == CodeUnit.lowerX
        {
            isHex = true
            cursor += 2
        }
        while cursor < limit {
            let unit = units[cursor]
            if CodeUnit.isIdentifierPart(unit) {
                let lowered = unit | CodeUnit.caseBit
                let exponent = isHex ? CodeUnit.lowerP : CodeUnit.lowerE
                cursor += 1
                if lowered == exponent && cursor < limit
                    && (units[cursor] == CodeUnit.plus || units[cursor] == CodeUnit.minus)
                {
                    cursor += 1
                }
            } else if unit == CodeUnit.dot && cursor + 1 < limit && CodeUnit.isDigit(units[cursor + 1]) {
                cursor += 1
            } else {
                break
            }
        }
        return cursor
    }

    func quotedEnd(from index: Int, quote: UInt16, limit: Int, escapes: Bool, multiline: Bool) -> Int {
        var cursor = index + 1
        while cursor < limit {
            let unit = units[cursor]
            if escapes && unit == CodeUnit.backslash {
                cursor += 2
                continue
            }
            if unit == quote { return cursor + 1 }
            if unit == CodeUnit.newline && !multiline { return cursor }
            cursor += 1
        }
        return limit
    }

    func isLineStartBefore(_ index: Int, lineStart: Int) -> Bool {
        var cursor = index
        while cursor > lineStart {
            if !CodeUnit.isBlank(units[cursor - 1]) { return false }
            cursor -= 1
        }
        return true
    }

    func matchesWord(_ word: String, at start: Int, end: Int, caseInsensitive: Bool) -> Bool {
        let wordUnits = Array(word.utf16)
        guard end - start == wordUnits.count else { return false }
        for offset in 0..<wordUnits.count {
            let unit = caseInsensitive ? CodeUnit.lowercased(units[start + offset]) : units[start + offset]
            if unit != wordUnits[offset] { return false }
        }
        return true
    }
}
