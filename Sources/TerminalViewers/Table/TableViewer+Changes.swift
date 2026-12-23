import AppKit
import InterfaceKit
import TerminalCore

extension TableViewer {
    private func changed() {
        ordering.cancel()
        editBalance += undo.isUndoing ? -1 : 1
        updateCount()
        host?.contentStateDidChange()
    }

    func setCell(row: Int, column: Int, value: String) {
        let old = model.value(row: row, column: column)
        model.setValue(value, row: row, column: column)
        undo.registerUndo(withTarget: self) { $0.setCell(row: row, column: column, value: old) }
        undo.setActionName(ViewerCopy.editCellAction)
        changed()
        if let displayRow = model.displayRow(of: row) {
            tableView.reloadData(
                forRowIndexes: IndexSet(integer: displayRow),
                columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns))
        }
    }

    func insertRow(_ values: [String], at row: Int, displayPosition: Int) {
        model.insertRow(values, at: row, displayPosition: displayPosition)
        undo.registerUndo(withTarget: self) { $0.removeRow(row) }
        undo.setActionName(ViewerCopy.insertRowBelow)
        changed()
        tableView.reloadData()
        tableView.select(row: displayPosition)
    }

    func removeRow(_ row: Int) {
        guard let removed = model.removeRow(row) else { return }
        undo.registerUndo(withTarget: self) {
            $0.insertRow(removed.values, at: row, displayPosition: removed.displayPosition)
        }
        undo.setActionName(ViewerCopy.deleteRow)
        changed()
        tableView.reloadData()
    }

    func insertColumn(_ values: [String]?, at column: Int) {
        model.insertColumn(values, at: column)
        undo.registerUndo(withTarget: self) { $0.removeColumn(column) }
        undo.setActionName(ViewerCopy.insertColumn)
        changed()
        rebuildColumns()
    }

    func removeColumn(_ column: Int) {
        let values = model.removeColumn(column)
        undo.registerUndo(withTarget: self) { $0.insertColumn(values, at: column) }
        undo.setActionName(ViewerCopy.deleteColumn)
        changed()
        rebuildColumns()
    }

    func replaceRows(_ rows: [[String]]) {
        let old = model.rows
        model.rows = rows
        model.sort = nil
        undo.registerUndo(withTarget: self) { $0.replaceRows(old) }
        undo.setActionName(ViewerCopy.saveInViewOrder)
        changed()
        rebuildColumns()
        recomputeOrder()
    }
}

extension TableViewer: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = tableView.clickedRow
        let column = dataColumn(at: tableView.clickedColumn)
        let hasRow = model.isValid(displayRow: row)
        func add(_ title: String, enabled: Bool, _ handler: @escaping (TableViewer) -> Void) {
            menu.add(title) { [weak self] in self.map(handler) }.isEnabled = enabled
        }
        add(ViewerCopy.insertRowBelow, enabled: allowsStructuralEdits) { $0.insertEmptyRow(below: row) }
        add(ViewerCopy.deleteRow, enabled: allowsStructuralEdits && hasRow) { $0.removeRow($0.model.order[row]) }
        add(ViewerCopy.copyRow, enabled: hasRow) { $0.copyRows(clicked: row) }
        add(ViewerCopy.copyCell, enabled: hasRow && column != nil) { $0.copyCell(displayRow: row, column: column ?? 0) }
        menu.addItem(.separator())
        add(ViewerCopy.insertColumn, enabled: allowsStructuralEdits) {
            $0.insertColumn(nil, at: column.map { $0 + 1 } ?? $0.model.columnCount)
        }
        add(
            ViewerCopy.deleteColumn, enabled: allowsStructuralEdits && column != nil && model.columnCount > 1
        ) { $0.removeColumn(column ?? 0) }
    }

    private func insertEmptyRow(below row: Int) {
        let values = [String](repeating: "", count: max(model.columnCount, 1))
        guard model.isValid(displayRow: row) else {
            insertRow(values, at: model.rows.count, displayPosition: model.order.count)
            return
        }
        insertRow(values, at: model.order[row] + 1, displayPosition: row + 1)
    }

    func copySelection() -> Bool {
        if let activeColumn, tableView.selectedRowIndexes.count == 1 {
            return copyCell(displayRow: tableView.selectedRow, column: activeColumn)
        }
        return copy(rows: Array(tableView.selectedRowIndexes))
    }

    private func copyRows(clicked row: Int) {
        let selection = tableView.selectedRowIndexes
        copy(rows: selection.contains(row) ? Array(selection) : [row])
    }

    @discardableResult
    private func copyCell(displayRow row: Int, column: Int) -> Bool {
        guard model.isValid(displayRow: row), column < model.columnCount else { return false }
        NSPasteboard.general.put(model.value(row: model.order[row], column: column))
        return true
    }

    @discardableResult
    private func copy(rows: [Int]) -> Bool {
        let lines = rows.filter { model.isValid(displayRow: $0) }.map { row in
            (0..<model.columnCount).map { model.displayValue(row, column: $0) }.joined(separator: "\t")
        }
        guard !lines.isEmpty else { return false }
        NSPasteboard.general.put(lines.joined(separator: "\n"))
        return true
    }
}
