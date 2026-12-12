import Foundation

struct WordTable: Sendable {
    private struct Entry: Sendable {
        let units: [UInt16]
        let kind: TokenKind
    }

    private static let offsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    private static let prime: UInt64 = 0x0000_0100_0000_01b3

    let caseInsensitive: Bool
    private var entries: [UInt64: [Entry]] = [:]
    private(set) var longestWord = 0

    init(caseInsensitive: Bool = false, _ groups: [(TokenKind, String)]) {
        self.caseInsensitive = caseInsensitive
        for (kind, words) in groups {
            for word in words.split(separator: " ") {
                var units = Array(word.utf16)
                if caseInsensitive { units = units.map(CodeUnit.lowercased) }
                let key = Self.hash(units, 0, units.count, lowercase: false)
                entries[key, default: []].append(Entry(units: units, kind: kind))
                longestWord = max(longestWord, units.count)
            }
        }
    }

    func kind(of units: [UInt16], _ start: Int, _ end: Int) -> TokenKind? {
        guard end - start <= longestWord else { return nil }
        let key = Self.hash(units, start, end, lowercase: caseInsensitive)
        guard let candidates = entries[key] else { return nil }
        for candidate in candidates where candidate.units.count == end - start {
            var matches = true
            for offset in 0..<candidate.units.count {
                var unit = units[start + offset]
                if caseInsensitive { unit = CodeUnit.lowercased(unit) }
                if unit != candidate.units[offset] {
                    matches = false
                    break
                }
            }
            if matches { return candidate.kind }
        }
        return nil
    }

    private static func hash(_ units: [UInt16], _ start: Int, _ end: Int, lowercase: Bool) -> UInt64 {
        var value = offsetBasis
        var index = start
        while index < end {
            let unit = lowercase ? CodeUnit.lowercased(units[index]) : units[index]
            value = (value ^ UInt64(unit)) &* prime
            index += 1
        }
        return value
    }
}
