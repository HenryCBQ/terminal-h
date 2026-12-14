import Foundation

public struct FuzzyText: Sendable, Equatable {
    public let scalars: [Unicode.Scalar]
    let startsWord: [Bool]

    public init(_ text: String) {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let scalars = Array(folded.unicodeScalars)
        self.scalars = scalars
        var starts: [Bool] = []
        starts.reserveCapacity(scalars.count)
        var previousIsBoundary = true
        for scalar in scalars {
            starts.append(previousIsBoundary)
            previousIsBoundary = Self.isBoundary(scalar)
        }
        startsWord = starts
    }

    public var isEmpty: Bool { scalars.isEmpty }

    private static func isBoundary(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII {
            let value = scalar.value
            return !((0x30...0x39).contains(value) || (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value))
        }
        let properties = scalar.properties
        return !properties.isAlphabetic && properties.numericType == nil && !properties.isGraphemeExtend
    }
}

public enum FuzzyMatcher {
    private static let consecutiveBonus = 5
    private static let wordStartBonus = 8
    private static let lengthPenaltyDivisor = 20
    private static let unmatched = Int.min / 2

    public static func words(of query: String) -> [FuzzyText] {
        query.split(separator: " ").map { FuzzyText(String($0)) }
    }

    public static func score(query: FuzzyText, in text: FuzzyText) -> Int? {
        if query.isEmpty { return 0 }
        guard isSubsequence(query.scalars, of: text.scalars) else { return nil }
        let best = bestAlignment(query.scalars, in: text)
        return best - text.scalars.count / lengthPenaltyDivisor
    }

    public static func score(words: [FuzzyText], fields: [FuzzyText]) -> Int? {
        if words.isEmpty { return 0 }
        var total = 0
        for word in words {
            guard let best = fields.compactMap({ score(query: word, in: $0) }).max() else { return nil }
            total += best
        }
        return total
    }

    public static func score(words: [FuzzyText], in text: FuzzyText) -> Int? {
        var total = 0
        for word in words {
            guard let value = score(query: word, in: text) else { return nil }
            total += value
        }
        return total
    }

    public static func score(query: String, fields: [String]) -> Int? {
        let words = words(of: query)
        if words.isEmpty { return 0 }
        return score(words: words, fields: fields.map(FuzzyText.init))
    }

    private static func isSubsequence(_ query: [Unicode.Scalar], of text: [Unicode.Scalar]) -> Bool {
        var index = 0
        for scalar in text where scalar == query[index] {
            index += 1
            if index == query.count { return true }
        }
        return false
    }

    private static func bestAlignment(_ query: [Unicode.Scalar], in text: FuzzyText) -> Int {
        let count = text.scalars.count
        return withUnsafeTemporaryAllocation(of: Int.self, capacity: 4 * count) { buffer in
            var previous = UnsafeMutableBufferPointer(rebasing: buffer[0..<count])
            var current = UnsafeMutableBufferPointer(rebasing: buffer[count..<(2 * count)])
            var previousRun = UnsafeMutableBufferPointer(rebasing: buffer[(2 * count)..<(3 * count)])
            var currentRun = UnsafeMutableBufferPointer(rebasing: buffer[(3 * count)..<(4 * count)])
            for (position, scalar) in text.scalars.enumerated() {
                previous[position] = scalar == query[0] ? 1 + startBonus(at: position, in: text) : unmatched
                previousRun[position] = startBonus(at: position, in: text)
            }
            for queryIndex in 1..<query.count {
                var bestBefore = unmatched
                for position in 0..<count {
                    if position >= 2 { bestBefore = max(bestBefore, previous[position - 2]) }
                    current[position] = unmatched
                    guard position > 0, text.scalars[position] == query[queryIndex] else { continue }
                    let bonus = startBonus(at: position, in: text)
                    let runBonus = max(bonus, previousRun[position - 1])
                    let extending =
                        previous[position - 1] == unmatched
                        ? unmatched : previous[position - 1] + 1 + consecutiveBonus + runBonus
                    let starting = bestBefore == unmatched ? unmatched : bestBefore + 1 + bonus
                    if extending >= starting {
                        current[position] = extending
                        currentRun[position] = runBonus
                    } else {
                        current[position] = starting
                        currentRun[position] = bonus
                    }
                }
                swap(&previous, &current)
                swap(&previousRun, &currentRun)
            }
            return previous.max() ?? unmatched
        }
    }

    private static func startBonus(at position: Int, in text: FuzzyText) -> Int {
        text.startsWord[position] ? wordStartBonus : 0
    }
}
