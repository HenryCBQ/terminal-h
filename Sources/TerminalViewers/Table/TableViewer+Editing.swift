import AppKit
import InterfaceKit
import TerminalCore

extension TableViewer: NSTextFieldDelegate {
    private func activate(column: Int?) {
        activeColumn = column
        if let column, let index = tableColumnIndex(of: column) { tableView.scrollColumnToVisible(index) }
        refreshActiveCell()
    }

    private func moveActiveColumn(by step: Int, wrapping: Bool) {
        guard model.columnCount > 0, tableView.selectedRow >= 0 else { return }
        var column = (activeColumn ?? (step > 0 ? -1 : model.columnCount)) + step
        var row = tableView.selectedRow
        if wrapping, column >= model.columnCount, row + 1 < model.order.count {
            column = 0
            row += 1
        } else if wrapping, column < 0, row > 0 {
            column = model.columnCount - 1
            row -= 1
        }
        if row != tableView.selectedRow {
            tableView.select(row: row)
        }
        activate(column: min(max(column, 0), model.columnCount - 1))
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard editing == nil else { return false }
        switch (event.keyCode, event.shortcutModifiers) {
        case (KeyCode.left, []): moveActiveColumn(by: -1, wrapping: false)
        case (KeyCode.right, []): moveActiveColumn(by: 1, wrapping: false)
        case (KeyCode.tab, []): moveActiveColumn(by: 1, wrapping: true)
        case (KeyCode.tab, .shift): moveActiveColumn(by: -1, wrapping: true)
        case (KeyCode.returnKey, []), (KeyCode.enter, []), (KeyCode.f2, []):
            guard tableView.selectedRowIndexes.count == 1 else { return false }
            beginEditing(displayRow: tableView.selectedRow, dataColumn: activeColumn ?? 0)
        default: return false
        }
        return true
    }

    func beginEditing(displayRow row: Int, dataColumn column: Int) {
        guard source.isEditable, row >= 0, model.isValid(displayRow: row), column < model.columnCount,
            let index = tableColumnIndex(of: column)
        else { return }
        tableView.scrollRowToVisible(row)
        tableView.scrollColumnToVisible(index)
        guard let cell = tableView.view(atColumn: index, row: row, makeIfNecessary: true) as? DataCellView else {
            return
        }
        activeColumn = column
        refreshActiveCell()
        let physical = model.order[row]
        editing = (physical, column, model.value(row: physical, column: column))
        cell.field.stringValue = model.value(row: physical, column: column)
        cell.field.isEditable = true
        cell.field.delegate = self
        tableView.window?.makeFirstResponder(cell.field)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let editing, let field = control as? NSTextField else { return false }
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            field.stringValue = editing.original
            tableView.window?.makeFirstResponder(tableView)
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            let forward = commandSelector == #selector(NSResponder.insertTab(_:))
            tableView.window?.makeFirstResponder(tableView)
            moveActiveColumn(by: forward ? 1 : -1, wrapping: true)
            beginEditing(displayRow: tableView.selectedRow, dataColumn: activeColumn ?? 0)
        case #selector(NSResponder.insertNewline(_:)):
            tableView.window?.makeFirstResponder(tableView)
            let next = tableView.selectedRow + 1
            if next < model.order.count {
                tableView.select(row: next)
            }
        default:
            return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let editing else { return }
        self.editing = nil
        field.isEditable = false
        field.delegate = nil
        if field.stringValue != editing.original {
            setCell(row: editing.row, column: editing.column, value: field.stringValue)
        }
        if tableView.window?.firstResponder == nil || tableView.window?.firstResponder === tableView.window {
            tableView.window?.makeFirstResponder(tableView)
        }
    }

    func pasteAtActiveCell() -> Bool {
        guard source.isEditable, tableView.selectedRowIndexes.count == 1,
            let pasted = NSPasteboard.general.string(forType: .string), !pasted.isEmpty
        else { return false }
        let firstRow = tableView.selectedRow
        let firstColumn = activeColumn ?? 0
        var lines = pasted.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.count > 1, lines.last?.isEmpty == true { lines.removeLast() }
        undo.beginUndoGrouping()
        for (rowOffset, line) in lines.enumerated() where model.isValid(displayRow: firstRow + rowOffset) {
            let physical = model.order[firstRow + rowOffset]
            for (columnOffset, value) in line.components(separatedBy: "\t").enumerated()
            where firstColumn + columnOffset < model.columnCount {
                let column = firstColumn + columnOffset
                if model.value(row: physical, column: column) != value {
                    setCell(row: physical, column: column, value: value)
                }
            }
        }
        undo.endUndoGrouping()
        undo.setActionName(ViewerCopy.pasteAction)
        return true
    }
}
