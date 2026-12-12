import Foundation

struct QuoteRule: Sendable {
    let delimiter: UInt16
    var escapes = true
    var multiline = false
    var interpolation = false
    var doubledEscape = false
    var characterLiteral = false
}

enum DollarStyle: Sendable {
    case none
    case prefixedIdentifier
    case shell
}

enum DirectiveStyle: Sendable {
    case none
    case preprocessor
    case hashWord
    case bracketAttribute
}

struct CodeGrammar: Sendable {
    var lineComments: [[UInt16]] = []
    var blockCommentOpen: [UInt16] = []
    var blockCommentClose: [UInt16] = []
    var quotes: [QuoteRule] = []
    var tripleQuotes = false
    var words: WordTable
    var capitalizedTypes = true
    var dollar: DollarStyle = .none
    var atAttributes = false
    var atVariables = false
    var directives: DirectiveStyle = .none
    var bangMacros = false
    var properties = true

    init(words: WordTable) {
        self.words = words
    }

    static func markers(_ list: String...) -> [[UInt16]] {
        list.map { Array($0.utf16) }
    }

    static func marker(_ text: String) -> [UInt16] {
        Array(text.utf16)
    }
}
