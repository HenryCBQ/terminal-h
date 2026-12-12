import Foundation

public struct HistoryList: Sendable {
    public static let capacity = 20_000

    public private(set) var commands: [String] = []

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
    }

    public mutating func append(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        commands.removeAll { $0 == trimmed }
        commands.append(trimmed)
        if commands.count > Self.capacity { commands.removeFirst(commands.count - Self.capacity) }
    }

    public func suggestion(for prefix: String) -> String? {
        guard !prefix.isEmpty, !prefix.contains("\n") else { return nil }
        return commands.last { $0.count > prefix.count && $0.hasPrefix(prefix) }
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
        var scored: [(command: String, score: Int, recency: Int)] = []
        for (recency, command) in commands.enumerated() {
            if let score = FuzzyMatcher.score(query: trimmed, fields: [command]) {
                scored.append((command, score, recency))
            }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.recency > $1.recency }
        return scored.prefix(limit).map(\.command)
    }
}
