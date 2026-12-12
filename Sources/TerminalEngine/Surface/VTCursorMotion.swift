enum VTCursorMotion {
    static func arrowPresses(in rows: [[VTCell]], columns: Int, from start: VTCellPosition, to end: VTCellPosition)
        -> Int
    {
        let startIndex = start.row * columns + start.column
        let endIndex = end.row * columns + end.column
        guard startIndex != endIndex, columns > 0 else { return 0 }
        let range = startIndex < endIndex ? startIndex..<endIndex : endIndex..<startIndex
        var characters = 0
        for index in range {
            let row = index / columns
            let column = index % columns
            guard row < rows.count, column < rows[row].count else {
                characters += 1
                continue
            }
            if !rows[row][column].attributes.contains(.spacer) { characters += 1 }
        }
        return startIndex < endIndex ? characters : -characters
    }
}
