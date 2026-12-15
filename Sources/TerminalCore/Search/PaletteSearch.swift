public enum PaletteEntry: Hashable, Sendable {
    case command(AppCommand)
    case snippet(Snippet)
    case theme(ThemePalette)

    public var title: String {
        switch self {
        case .command(let command): return command.title
        case .snippet(let snippet): return snippet.title
        case .theme(let theme): return "Tema: " + theme.name
        }
    }

    public var detail: String {
        switch self {
        case .command: return ""
        case .snippet(let snippet): return snippet.command
        case .theme(let theme): return theme.isLight ? "claro" : "oscuro"
        }
    }

    public var badge: String {
        switch self {
        case .command(let command): return command.shortcut?.symbol ?? ""
        case .snippet(let snippet): return snippet.category
        case .theme: return "tema"
        }
    }

    public var isDangerous: Bool {
        if case .snippet(let snippet) = self { return snippet.isDangerous }
        return false
    }
}

public struct PaletteIndex: Sendable {
    private struct Item: Sendable {
        let entry: PaletteEntry
        let fields: [FuzzyText]
    }

    public let snippets: [Snippet]
    private let commands: [Item]
    private let themes: [Item]
    private let snippetItems: [Item]

    public init(commands: [AppCommand], snippets: [Snippet], themes: [ThemePalette] = []) {
        self.snippets = snippets
        self.commands = commands.map { Item(entry: .command($0), fields: [FuzzyText($0.title)]) }
        self.themes = themes.map {
            Item(entry: .theme($0), fields: [FuzzyText("Tema " + $0.name), FuzzyText("theme " + $0.id)])
        }
        snippetItems = snippets.map {
            Item(
                entry: .snippet($0),
                fields: [
                    FuzzyText($0.title), FuzzyText($0.command), FuzzyText($0.category + " " + ($0.keywords ?? "")),
                ])
        }
    }

    public func rank(query: String, lastUsed: (Snippet) -> Double) -> [PaletteEntry] {
        let words = FuzzyMatcher.words(of: query.trimmingCharacters(in: .whitespaces))
        var scored: [(entry: PaletteEntry, score: Int, recency: Double)] = []
        for item in commands {
            if let score = FuzzyMatcher.score(words: words, fields: item.fields) {
                scored.append((item.entry, score + PaletteSearch.commandBoost, 0))
            }
        }
        if !words.isEmpty {
            for item in themes {
                if let score = FuzzyMatcher.score(words: words, fields: item.fields) {
                    scored.append((item.entry, score + PaletteSearch.commandBoost, 0))
                }
            }
        }
        for item in snippetItems {
            guard let score = FuzzyMatcher.score(words: words, fields: item.fields) else { continue }
            if case .snippet(let snippet) = item.entry { scored.append((item.entry, score, lastUsed(snippet))) }
        }
        let ordered = scored.enumerated().sorted { lhs, rhs in
            let (left, right) = (lhs.element, rhs.element)
            if !words.isEmpty, left.score != right.score { return left.score > right.score }
            if left.recency != right.recency { return left.recency > right.recency }
            return lhs.offset < rhs.offset
        }
        return ordered.prefix(PaletteSearch.resultLimit).map(\.element.entry)
    }
}

public enum PaletteSearch {
    public static let commandBoost = 3
    public static let resultLimit = 200

    public static func rank(
        query: String,
        commands: [AppCommand],
        snippets: [Snippet],
        themes: [ThemePalette] = [],
        lastUsed: (Snippet) -> Double
    ) -> [PaletteEntry] {
        PaletteIndex(commands: commands, snippets: snippets, themes: themes).rank(query: query, lastUsed: lastUsed)
    }
}
