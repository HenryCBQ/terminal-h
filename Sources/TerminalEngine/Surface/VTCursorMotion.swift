enum VTCursorMotion {
    static let maximumPresses = 1_000

    static func arrowPresses(
        in rows: [[VTCell]], columns: Int, wraps: [Bool] = [], from start: VTCellPosition, to end: VTCellPosition
    ) -> Int {
        let startIndex = start.row * columns + start.column
        let endIndex = end.row * columns + end.column
        guard startIndex != endIndex, columns > 0 else { return 0 }
        let range = startIndex < endIndex ? startIndex..<endIndex : endIndex..<startIndex
        let lastRow = (range.upperBound - 1) / columns
        var lineBreakColumn: [Int: Int] = [:]
        var characters = 0
        for index in range {
            let row = index / columns
            let column = index % columns
            guard row < rows.count, column < rows[row].count else {
                characters += 1
                continue
            }
            if row < lastRow, row < wraps.count, !wraps[row] {
                let limit = lineBreakColumn[row] ?? contentLength(of: rows[row])
                lineBreakColumn[row] = limit
                if column > limit { continue }
            }
            if !rows[row][column].attributes.contains(.spacer) { characters += 1 }
        }
        let capped = min(characters, maximumPresses)
        return startIndex < endIndex ? capped : -capped
    }

    private static func contentLength(of row: [VTCell]) -> Int {
        (row.lastIndex { !$0.text.isEmpty && $0.text != " " } ?? -1) + 1
    }

    static func inputRows(in rows: [[VTCell]], promptRow: Int?, cursorRow: Int) -> ClosedRange<Int>? {
        guard rows.indices.contains(cursorRow) else { return nil }
        let first = promptRow.map { min(max($0, 0), cursorRow) } ?? cursorRow
        var last = cursorRow
        while last + 1 < rows.count, !isBlank(rows[last + 1]) { last += 1 }
        return first...last
    }

    private static func isBlank(_ row: [VTCell]) -> Bool {
        row.allSatisfy { $0.text.isEmpty || $0.text == " " }
    }
}
