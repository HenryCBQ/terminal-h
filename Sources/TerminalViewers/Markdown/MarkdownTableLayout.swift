import Foundation

enum MarkdownTableAlignment: Equatable {
    case left
    case center
    case right
}

struct MarkdownTableLayout: Equatable {
    static let maximumColumnCharacters = 48
    static let longestWordWeight = 1.5
    static let minimumShareOfEqualSplit = 0.45
    static let averageCharacterWidth = 7.6
    static let naturalWidthSlack = 1.25
    static let totalPercentage = 100.0

    let naturalWidth: Double
    let columnPercentages: [Double]

    init(rows: [[String]], columnCount: Int, cellChrome: Double, characterWidth: Double = averageCharacterWidth) {
        guard columnCount > 0 else {
            naturalWidth = 0
            columnPercentages = []
            return
        }
        var natural = [Int](repeating: 1, count: columnCount)
        var words = [Int](repeating: 1, count: columnCount)
        for row in rows {
            for (column, cell) in row.enumerated() where column < columnCount {
                natural[column] = max(natural[column], cell.count)
                words[column] = max(words[column], Self.longestWord(in: cell))
            }
        }
        let weights = (0..<columnCount).map { column in
            max(
                Double(words[column]) * Self.longestWordWeight,
                Double(min(Self.maximumColumnCharacters, natural[column])))
        }
        let total = weights.reduce(0, +)
        let floor = Self.totalPercentage / Double(columnCount) * Self.minimumShareOfEqualSplit
        let raised = weights.map { max(floor, $0 / total * Self.totalPercentage) }
        let scale = Self.totalPercentage / raised.reduce(0, +)
        columnPercentages = raised.map { $0 * scale }
        naturalWidth = natural.reduce(0.0) { total, characters in
            total + Double(characters) * characterWidth * Self.naturalWidthSlack + cellChrome
        }
    }

    static func longestWord(in text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).map(\.count).max() ?? 0
    }
}
