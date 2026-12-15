import Foundation

struct VTRowText: Equatable {
    let text: String
    let cellOfUnit: [Int]

    init(cells: [VTCell]) {
        self.init(rows: [cells], width: cells.count)
    }

    init(rows: [[VTCell]], width: Int) {
        var text = ""
        var cellOfUnit: [Int] = []
        for (rowIndex, cells) in rows.enumerated() {
            for (index, cell) in cells.enumerated() where !cell.attributes.contains(.spacer) {
                let piece = cell.text.isEmpty ? " " : cell.text
                for _ in piece.utf16 { cellOfUnit.append(rowIndex * width + index) }
                text += piece
            }
        }
        self.text = text
        self.cellOfUnit = cellOfUnit
    }

    static func logicalLine(in frame: VTFrame, row: Int, column: Int) -> (text: VTRowText, cell: Int)? {
        guard frame.rows.indices.contains(row) else { return nil }
        let wraps = frame.wrapsIntoNextRow
        var first = row
        while first > 0, first - 1 < wraps.count, wraps[first - 1] { first -= 1 }
        var last = row
        while last + 1 < frame.rows.count, last < wraps.count, wraps[last] { last += 1 }
        let text = VTRowText(rows: Array(frame.rows[first...last]), width: frame.columns)
        return (text, (row - first) * frame.columns + column)
    }
}
