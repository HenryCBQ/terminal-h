import Foundation

enum MarkdownTableAlignment: Equatable {
    case left
    case center
    case right
}

enum MarkdownTableLayout {
    static let separator = " │ "
    static let ruleJoint = "─┼─"
    static let ruleCharacter: Character = "─"

    static func lines(rows: [[String]], alignments: [MarkdownTableAlignment]) -> [String] {
        let columnCount = rows.reduce(0) { max($0, $1.count) }
        guard columnCount > 0 else { return [] }
        var widths = [Int](repeating: 1, count: columnCount)
        for row in rows {
            for (column, cell) in row.enumerated() {
                widths[column] = max(widths[column], cell.count)
            }
        }
        var lines: [String] = []
        for (index, row) in rows.enumerated() {
            let cells = (0..<columnCount).map { column in
                pad(
                    column < row.count ? row[column] : "", width: widths[column],
                    alignment: alignment(column, alignments))
            }
            lines.append(cells.joined(separator: separator))
            if index == 0 {
                lines.append(widths.map { String(repeating: ruleCharacter, count: $0) }.joined(separator: ruleJoint))
            }
        }
        return lines
    }

    private static func alignment(_ column: Int, _ alignments: [MarkdownTableAlignment]) -> MarkdownTableAlignment {
        column < alignments.count ? alignments[column] : .left
    }

    static func pad(_ text: String, width: Int, alignment: MarkdownTableAlignment) -> String {
        let gap = max(0, width - text.count)
        switch alignment {
        case .left: return text + String(repeating: " ", count: gap)
        case .right: return String(repeating: " ", count: gap) + text
        case .center:
            let left = gap / 2
            return String(repeating: " ", count: left) + text + String(repeating: " ", count: gap - left)
        }
    }
}
