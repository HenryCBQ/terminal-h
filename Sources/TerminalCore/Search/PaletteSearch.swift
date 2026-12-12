public enum PaletteEntry: Hashable, Sendable {
    case command(AppCommand)
    case snippet(Snippet)

    public var title: String {
        switch self {
        case .command(let command): return command.title
        case .snippet(let snippet): return snippet.title
        }
    }

    public var detail: String {
        switch self {
        case .command: return ""
        case .snippet(let snippet): return snippet.command
        }
    }

    public var badge: String {
        switch self {
        case .command(let command): return command.shortcut?.symbol ?? ""
        case .snippet(let snippet): return snippet.category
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
        lastUsed: (Snippet) -> Double
    ) -> [PaletteEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var scored: [(entry: PaletteEntry, score: Int, recency: Double)] = []
        for command in commands {
            if let score = FuzzyMatcher.score(query: trimmed, fields: [command.title]) {
                scored.append((.command(command), score + commandBoost, 0))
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
