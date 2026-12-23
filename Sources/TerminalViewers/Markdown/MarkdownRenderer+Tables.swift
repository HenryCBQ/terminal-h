import AppKit
import InterfaceKit
import TerminalCore

extension MarkdownRenderer {
    static func tableIdentity(_ intent: PresentationIntent?) -> Int? {
        intent?.components.first { if case .table = $0.kind { return true } else { return false } }?.identity
    }

    func appendTable(
        _ blocks: ArraySlice<Block>, in parsed: AttributedString, to output: NSMutableAttributedString
    ) {
        let rows = Self.tableRows(blocks, in: parsed)
        let columnCount = rows.reduce(0) { max($0, ($1.cells.keys.max() ?? -1) + 1) }
        guard columnCount > 0 else { return }
        let alignments = Self.tableAlignments(blocks.first?.intent)
        let plainRows = rows.map { row in
            (0..<columnCount).map { row.cells[$0].map { String($0.characters) } ?? "" }
        }
        let layout = MarkdownTableLayout(
            rows: plainRows, columnCount: columnCount,
            cellChrome: Double(style.cellPadding * 2 + MarkdownStyle.cellBorder), characterWidth: style.characterWidth)
        let table = NSTextTable()
        table.numberOfColumns = columnCount
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        if layout.naturalWidth < style.compactTableWidth {
            table.setContentWidth(CGFloat(layout.naturalWidth), type: .absoluteValueType)
        } else {
            table.setContentWidth(100, type: .percentageValueType)
        }
        table.hidesEmptyCells = false
        let headerFont = style.bodyFont.bold
        for (rowIndex, row) in rows.enumerated() {
            for column in 0..<columnCount {
                let cell = tableCell(
                    table: table, row: rowIndex, column: column, width: CGFloat(layout.columnPercentages[column]),
                    isHeader: row.isHeader,
                    isLastRow: rowIndex == rows.count - 1)
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [cell]
                paragraph.lineHeightMultiple = MarkdownStyle.cellLineHeightMultiple
                paragraph.alignment = Self.textAlignment(column < alignments.count ? alignments[column] : .left)
                let font = row.isHeader ? headerFont : style.bodyFont
                let start = output.length
                if let content = row.cells[column] {
                    output.append(inline(content, font: font, color: style.text))
                }
                output.append(NSAttributedString(string: "\n", attributes: [.font: font]))
                output.addAttribute(
                    .paragraphStyle, value: paragraph, range: NSRange(location: start, length: output.length - start))
            }
        }
    }

    private func tableCell(
        table: NSTextTable, row: Int, column: Int, width: CGFloat, isHeader: Bool, isLastRow: Bool
    ) -> NSTextTableBlock {
        let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        cell.setContentWidth(width, type: .percentageValueType)
        cell.setWidth(style.cellPadding, type: .absoluteValueType, for: .padding)
        var edges: [NSRectEdge] = [.maxX, .maxY]
        if column == 0 { edges.append(.minX) }
        if row == 0 { edges.append(.minY) }
        for edge in edges {
            cell.setWidth(MarkdownStyle.cellBorder, type: .absoluteValueType, for: .border, edge: edge)
        }
        cell.setBorderColor(style.tableBorder)
        cell.verticalAlignment = .topAlignment
        if isHeader { cell.backgroundColor = style.tableHeaderFill }
        if isLastRow {
            cell.setWidth(style.blockSpacing, type: .absoluteValueType, for: .margin, edge: .maxY)
        }
        return cell
    }

    private struct TableRow {
        var isHeader: Bool
        var cells: [Int: AttributedSubstring] = [:]
    }

    private static func tableRows(_ blocks: ArraySlice<Block>, in parsed: AttributedString) -> [TableRow] {
        var rows: [TableRow] = []
        var rowIdentity: Int?
        for block in blocks {
            guard let components = block.intent?.components else { continue }
            var column = 0
            var isHeader = false
            var identity: Int?
            for component in components {
                switch component.kind {
                case .tableCell(let index): column = index
                case .tableHeaderRow:
                    isHeader = true
                    identity = component.identity
                case .tableRow: identity = component.identity
                default: break
                }
            }
            if identity != rowIdentity || rows.isEmpty {
                rows.append(TableRow(isHeader: isHeader))
                rowIdentity = identity
            }
            rows[rows.count - 1].cells[column] = parsed[block.range]
        }
        return rows
    }

    private static func tableAlignments(_ intent: PresentationIntent?) -> [MarkdownTableAlignment] {
        for component in intent?.components ?? [] {
            guard case .table(let columns) = component.kind else { continue }
            return columns.map { column in
                switch column.alignment {
                case .center: return .center
                case .right: return .right
                default: return .left
                }
            }
        }
        return []
    }

    private static func textAlignment(_ alignment: MarkdownTableAlignment) -> NSTextAlignment {
        switch alignment {
        case .left: return .natural
        case .center: return .center
        case .right: return .right
        }
    }

}
