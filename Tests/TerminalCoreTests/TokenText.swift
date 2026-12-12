import Foundation

@testable import TerminalCore

struct TokenText: Equatable, CustomStringConvertible {
    let kind: TokenKind
    let text: String

    init(_ kind: TokenKind, _ text: String) {
        self.kind = kind
        self.text = text
    }

    var description: String { "\(kind):\(text)" }

    static func of(_ tokens: [SyntaxToken], in source: String) -> [TokenText] {
        let string = source as NSString
        return tokens.map { token in
            let range = NSRange(location: token.range.lowerBound, length: token.range.count)
            return TokenText(token.kind, string.substring(with: range))
        }
    }

    static func highlight(_ source: String, as language: SyntaxLanguage) -> [TokenText] {
        of(SyntaxHighlighter.tokens(in: source, language: language), in: source)
    }

    static func isWellFormed(_ tokens: [SyntaxToken], length: Int) -> Bool {
        var previousEnd = 0
        for token in tokens {
            guard token.range.lowerBound >= previousEnd, !token.range.isEmpty, token.range.upperBound <= length else {
                return false
            }
            previousEnd = token.range.upperBound
        }
        return true
    }
}
