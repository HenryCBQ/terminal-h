import Foundation

public struct HistoryList: Sendable {
    public static let capacity = 20_000

    public private(set) var commands: [String] = []
    private var searchable: [FuzzyText] = []

    public init(_ commands: [String] = []) {
        var seen = Set<String>()
        var kept: [String] = []
        for command in commands.reversed() {
            let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            kept.append(trimmed)
            if kept.count == Self.capacity { break }
        }
        self.commands = kept.reversed()
        searchable = self.commands.map(FuzzyText.init)
    }

    public mutating func append(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = commands.firstIndex(of: trimmed) {
            commands.remove(at: existing)
            searchable.remove(at: existing)
        }
        commands.append(trimmed)
        searchable.append(FuzzyText(trimmed))
        if commands.count > Self.capacity {
            let excess = commands.count - Self.capacity
            commands.removeFirst(excess)
            searchable.removeFirst(excess)
        }
    }

    public func suggestion(for prefix: String) -> String? {
        guard !prefix.isEmpty, !prefix.contains("\n") else { return nil }
        let length = prefix.utf8.count
        return commands.last { $0.utf8.count > length && $0.hasPrefix(prefix) }
    }

    public func step(from index: Int?, prefix: String, older: Bool) -> (index: Int, command: String)? {
        var position = index ?? commands.count
        while true {
            position += older ? -1 : 1
            guard commands.indices.contains(position) else { return nil }
            if prefix.isEmpty || commands[position].hasPrefix(prefix) { return (position, commands[position]) }
        }
    }

    public func matches(_ query: String, limit: Int = 200) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return Array(commands.reversed().prefix(limit)) }
        let words = FuzzyMatcher.words(of: trimmed)
        var scored: [(command: String, score: Int, recency: Int)] = []
        for (recency, text) in searchable.enumerated() {
            if let score = FuzzyMatcher.score(words: words, in: text) {
                scored.append((commands[recency], score, recency))
            }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.recency > $1.recency }
        return scored.prefix(limit).map(\.command)
    }
}
