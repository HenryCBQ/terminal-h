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
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var scored: [(entry: PaletteEntry, score: Int, recency: Double)] = []
        for command in commands {
            if let score = FuzzyMatcher.score(query: trimmed, fields: [command.title]) {
                scored.append((.command(command), score + commandBoost, 0))
            }
        }
        if !trimmed.isEmpty {
            for theme in themes {
                if let score = FuzzyMatcher.score(query: trimmed, fields: ["Tema " + theme.name, "theme " + theme.id]) {
                    scored.append((.theme(theme), score + commandBoost, 0))
                }
            }
        }
        for snippet in snippets {
            let fields = [snippet.title, snippet.command, snippet.category + " " + (snippet.keywords ?? "")]
            if let score = FuzzyMatcher.score(query: trimmed, fields: fields) {
                scored.append((.snippet(snippet), score, lastUsed(snippet)))
            }
        }
        let ordered = scored.enumerated().sorted { lhs, rhs in
            let (left, right) = (lhs.element, rhs.element)
            if !trimmed.isEmpty, left.score != right.score { return left.score > right.score }
            if left.recency != right.recency { return left.recency > right.recency }
            return lhs.offset < rhs.offset
        }
        return ordered.prefix(resultLimit).map(\.element.entry)
    }
}
