import AppKit
import InterfaceKit
import TerminalCore

extension TableViewer: NSTableViewDataSource, NSTableViewDelegate {
    enum Layout {
        static let headerPadding: CGFloat = 12
        static let rowPadding: CGFloat = 8
        static let rowNumberPadding: CGFloat = 20
        static let rowNumberScale: CGFloat = 0.85
        static let minimumRowNumberDigits = 2
        static let alternateRowShade: CGFloat = 0.035
    }

    private static let cellIdentifier = NSUserInterfaceItemIdentifier("cell")
    private static let rowNumberIdentifier = NSUserInterfaceItemIdentifier("rowNumber")
    private static let rowViewIdentifier = NSUserInterfaceItemIdentifier("rowView")

    func numberOfRows(in tableView: NSTableView) -> Int {
        model.order.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn as? DataColumn, model.isValid(displayRow: row) else { return nil }
        let identifier = column.isRowNumber ? Self.rowNumberIdentifier : Self.cellIdentifier
        let cell = tableView.reuse(identifier) { DataCellView(identifier: identifier) }
        if cell.styleGeneration != styleGeneration {
            cell.styleGeneration = styleGeneration
            cell.field.font =
                column.isRowNumber
                ? .monospacedDigitSystemFont(
                    ofSize: theme.font.pointSize * Layout.rowNumberScale, weight: .regular) : theme.font
            cell.field.textColor = column.isRowNumber ? theme.muted : theme.foreground
            cell.field.alignment = column.isRowNumber ? .right : .left
        }
        if column.isRowNumber {
            cell.field.stringValue = String(model.order[row] + 1)
        } else {
            cell.field.stringValue = model.displayValue(row, column: column.dataIndex)
        }
        cell.activeColor = theme.accent
        cell.isActive = isActiveCell(row: row, column: column)
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.reuse(Self.rowViewIdentifier) { DataRowView() }
        rowView.selectionColor = rowSelectionColor
        return rowView
    }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        styleRowView(rowView, row: row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        refreshActiveCell()
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        if let descriptor = tableView.sortDescriptors.first, let key = descriptor.key, let column = Int(key) {
            model.sort = TableSort(column: column, ascending: descriptor.ascending)
        } else {
            model.sort = nil
        }
        headerView.needsDisplay = true
        recomputeOrder()
    }

    private func isActiveCell(row: Int, column: DataColumn) -> Bool {
        !column.isRowNumber && column.dataIndex == activeColumn && tableView.selectedRow == row
            && tableView.selectedRowIndexes.count == 1
    }

    func refreshActiveCell() {
        for row in tableView.visibleRows {
            for (index, column) in tableView.tableColumns.enumerated() {
                guard let column = column as? DataColumn,
                    let cell = tableView.view(atColumn: index, row: row, makeIfNecessary: false) as? DataCellView
                else { continue }
                cell.isActive = isActiveCell(row: row, column: column)
            }
        }
    }

    func tableColumnIndex(of dataColumn: Int) -> Int? {
        tableView.tableColumns.firstIndex { ($0 as? DataColumn)?.dataIndex == dataColumn }
    }

    func dataColumn(at index: Int) -> Int? {
        guard index >= 0, index < tableView.tableColumns.count,
            let column = tableView.tableColumns[index] as? DataColumn, !column.isRowNumber
        else { return nil }
        return column.dataIndex
    }

    private var headerHeight: CGFloat { theme.font.lineHeight + Layout.headerPadding }

    func styleTable(resizingFrom oldSize: CGFloat) {
        styleGeneration += 1
        tableView.backgroundColor = theme.background
        tableView.gridColor = theme.divider
        scrollView.backgroundColor = theme.background
        headerView.fill = theme.chrome
        headerView.divider = theme.divider
        headerView.frame.size.height = headerHeight
        tableView.rowHeight = theme.font.lineHeight + Layout.rowPadding
        scaleColumns(from: oldSize)
        tableView.tableColumns.forEach(styleHeader)
        headerView.needsDisplay = true
        tableView.enumerateAvailableRowViews { rowView, row in self.styleRowView(rowView, row: row) }
        tableView.reloadData()
    }

    private func scaleColumns(from oldSize: CGFloat) {
        guard oldSize != theme.font.pointSize, oldSize > 0 else { return }
        let ratio = theme.font.pointSize / oldSize
        for column in tableView.tableColumns {
            if (column as? DataColumn)?.isRowNumber == true { column.minWidth *= ratio }
            column.width *= ratio
        }
        scrollView.tile()
    }

    func rebuildColumns(keepingWidths: Bool = true) {
        var keptWidths: [Int: CGFloat] = [:]
        if keepingWidths, tableView.tableColumns.count - 1 == model.columnCount {
            for case let column as DataColumn in tableView.tableColumns where !column.isRowNumber {
                keptWidths[column.dataIndex] = column.width
            }
        }
        for column in tableView.tableColumns.reversed() {
            tableView.removeTableColumn(column)
        }
        if let active = activeColumn, active >= model.columnCount { activeColumn = nil }
        let characterWidth = ("0" as NSString).size(withAttributes: [.font: theme.font]).width
        let rowNumberColumn = DataColumn(dataIndex: -1)
        let digits = max(Layout.minimumRowNumberDigits, String(model.rows.count).count)
        rowNumberColumn.width = CGFloat(digits) * characterWidth * 0.9 + Layout.rowNumberPadding
        rowNumberColumn.minWidth = rowNumberColumn.width
        rowNumberColumn.resizingMask = []
        rowNumberColumn.headerCell = DataHeaderCell(textCell: ViewerCopy.rowNumberTitle)
        tableView.addTableColumn(rowNumberColumn)
        let sample = model.rows[model.dataRows.prefix(ColumnWidthEstimator.sampleSize)]
        let widths = ColumnWidthEstimator.widths(
            header: model.headerRow, sample: sample, columnCount: model.columnCount, characterWidth: characterWidth)
        for index in 0..<model.columnCount {
            let column = DataColumn(dataIndex: index)
            column.width = keptWidths[index] ?? widths[index]
            column.minWidth = ColumnWidthEstimator.minimumWidth / 2
            column.maxWidth = ColumnWidthEstimator.maximumWidth * 4
            column.headerCell = DataHeaderCell(textCell: model.headerTitle(index))
            column.sortDescriptorPrototype = NSSortDescriptor(key: String(index), ascending: true)
            tableView.addTableColumn(column)
        }
        for column in tableView.tableColumns {
            styleHeader(column)
        }
        let sort = model.sort.map { [NSSortDescriptor(key: String($0.column), ascending: $0.ascending)] } ?? []
        if tableView.sortDescriptors != sort { tableView.sortDescriptors = sort }
        tableView.reloadData()
        updateCount()
    }

    private func styleHeader(_ column: NSTableColumn) {
        guard let cell = column.headerCell as? DataHeaderCell, let dataColumn = column as? DataColumn else { return }
        cell.fill = theme.chrome
        cell.titleColor = theme.foreground
        cell.mutedColor = theme.muted
        cell.divider = theme.divider
        cell.titleFont = theme.font.bold
        cell.sortKey = dataColumn.isRowNumber ? nil : String(dataColumn.dataIndex)
        cell.alignsRight = dataColumn.isRowNumber
    }

    private func styleRowView(_ rowView: NSTableRowView, row: Int) {
        rowView.backgroundColor =
            row % 2 == 1
            ? theme.background.blended(withFraction: Layout.alternateRowShade, of: theme.foreground)
                ?? theme.background : theme.background
        (rowView as? DataRowView)?.selectionColor = rowSelectionColor
    }

    private var rowSelectionColor: NSColor {
        copyBlink.isLit ? NSColor(theme.palette.textSelection) : theme.selection
    }

    func refreshRowSelection() {
        tableView.enumerateAvailableRowViews { rowView, _ in
            (rowView as? DataRowView)?.selectionColor = self.rowSelectionColor
        }
    }
}
