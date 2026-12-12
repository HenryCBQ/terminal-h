import Foundation

public enum FuzzyMatcher {
    private static let consecutiveBonus = 5
    private static let wordStartBonus = 8
    private static let lengthPenaltyDivisor = 20

    public static func normalize(_ text: String) -> [Character] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
    }

    public static func score(query: [Character], in text: [Character]) -> Int? {
        if query.isEmpty { return 0 }
        var total = 0
        var queryIndex = 0
        var previousMatch = -2
        for (textIndex, character) in text.enumerated() where queryIndex < query.count {
            guard character == query[queryIndex] else { continue }
            var gain = 1
            if textIndex == previousMatch + 1 { gain += consecutiveBonus }
            if textIndex == 0 || isBoundary(text[textIndex - 1]) { gain += wordStartBonus }
            total += gain
            previousMatch = textIndex
            queryIndex += 1
        }
        guard queryIndex == query.count else { return nil }
        return total - text.count / lengthPenaltyDivisor
    }

    public static func score(query: String, fields: [String]) -> Int? {
        let words = query.split(separator: " ").map { normalize(String($0)) }
        if words.isEmpty { return 0 }
        let haystacks = fields.map(normalize)
        var total = 0
        for word in words {
            guard let best = haystacks.compactMap({ score(query: word, in: $0) }).max() else { return nil }
            total += best
        }
        return total
    }

    private static func isBoundary(_ character: Character) -> Bool {
        !character.isLetter && !character.isNumber
    }
}
