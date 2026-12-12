import Foundation

public enum TokenKind: Sendable, Hashable {
    case keyword, type, string, number, comment, function, property, constant, variable, `operator`, tag, attribute
    case heading, emphasis, link, key, punctuation
}

public struct SyntaxToken: Equatable, Sendable {
    public let kind: TokenKind
    public let range: Range<Int>

    public init(kind: TokenKind, range: Range<Int>) {
        self.kind = kind
        self.range = range
    }
}

public enum SyntaxHighlighter {
    public static func tokens(in text: String, language: SyntaxLanguage) -> [SyntaxToken] {
        guard language != .plain else { return [] }
        return tokens(units: Array(text.utf16), language: language)
    }

    static func tokens(units: [UInt16], language: SyntaxLanguage) -> [SyntaxToken] {
        if let grammar = CodeGrammars.grammar(for: language) {
            return CodeScanner.tokens(units, grammar: grammar)
        }
        switch language {
        case .shell: return ShellScanner.scan(units).tokens
        case .json: return JSONScanner.tokens(units)
        case .yaml: return YAMLScanner.tokens(units)
        case .toml: return TOMLScanner.tokens(units, isINI: false)
        case .ini: return TOMLScanner.tokens(units, isINI: true)
        case .dotenv: return DotenvScanner.tokens(units)
        case .markdown: return MarkdownScanner.tokens(units)
        case .html: return MarkupScanner.tokens(units, isHTML: true)
        case .xml: return MarkupScanner.tokens(units, isHTML: false)
        case .css: return CSSScanner.tokens(units)
        case .diff: return DiffScanner.tokens(units)
        default: return []
        }
    }
}
