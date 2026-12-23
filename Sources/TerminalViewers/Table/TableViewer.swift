import AppKit
import TerminalCore

final class TableViewer: NSObject, ViewerContent, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate,
    NSTextFieldDelegate
{
    enum Layout {
        static let headerPadding: CGFloat = 12
        static let rowPadding: CGFloat = 8
        static let filterWidth: CGFloat = 180
        static let filterMinimumWidth: CGFloat = 90
        static let rowNumberPadding: CGFloat = 20
        static let minimumRowNumberDigits = 2
    }

    private static let cellIdentifier = NSUserInterfaceItemIdentifier("cell")
    private static let rowNumberIdentifier = NSUserInterfaceItemIdentifier("rowNumber")
    private static let rowViewIdentifier = NSUserInterfaceItemIdentifier("rowView")

    let view: NSView
    private weak var host: ViewerHost?
    private var source: TableSource
    private var sheetIndex = 0
    private var model: TableModel
    private var theme: ViewerTheme
    private let scrollView = NSScrollView()
    private let tableView = DataTableView()
    private let headerView = DataHeaderView()
    private let undo = UndoManager()
    private let queue = DispatchQueue(label: "terminal-h.viewers.table", qos: .userInitiated)
    private var orderGeneration = 0
    private var styleGeneration = 0
    private var editBalance = 0
    private var editing: (row: Int, column: Int, original: String)?
    private var sheetRows: [Int: [[String]]] = [:]
    private var pendingWorkbook: Data?
    private let filterField = NSSearchField()
    private let countLabel = ViewerControls.label()
    private let readOnlyLabel = ViewerControls.label(ViewerCopy.readOnly)
    private let optionsButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let sheetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var headerItem: NSMenuItem?
    private var activeColumn: Int?
    private var orderCancellation: CancellationFlag?

    private final class CancellationFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    private enum KeyCode {
        static let returnKey: UInt16 = 36
        static let tab: UInt16 = 48
        static let enter: UInt16 = 76
        static let f2: UInt16 = 120
        static let left: UInt16 = 123
        static let right: UInt16 = 124
    }

    init(source: TableSource, theme: ViewerTheme, host: ViewerHost) {
        self.source = source
        self.theme = theme
        self.host = host
        model = TableModel(rows: source.sheets.first?.rows ?? [], hasHeader: true)
        view = scrollView
        super.init()
        configureTable()
        configureControls()
        apply(theme: theme)
        rebuildColumns()
    }

    var accessoryViews: [NSView] {
        var views: [NSView] = []
        if source.sheets.count > 1 { views.append(sheetPopup) }
        if !source.isEditable { views.append(readOnlyLabel) }
        views += [countLabel, filterField, optionsButton]
        return views
    }

    var kindDescription: String {
        let name =
            source.sheets.count > 1 || source.isWorkbook
            ? "\(source.kindName) · \(source.sheets[sheetIndex].name)" : source.kindName
        return ViewerCopy.tableDescription(
            kindName: name, visibleRows: model.order.count, totalRows: model.dataRowCount, columns: model.columnCount)
    }

    var hasUnsavedChanges: Bool { editBalance != 0 || editing != nil }

    var isEditable: Bool { source.isEditable }

    private var allowsStructuralEdits: Bool { source.isEditable && !source.isWorkbook }

    var focusView: NSView? { tableView }

    func serializedData() throws -> Data {
        guard source.isEditable else { throw ViewerError(message: ViewerCopy.readOnly) }
        if editing != nil {
            tableView.window?.makeFirstResponder(tableView)
        }
        guard source.isWorkbook else { return try source.serialized(rows: model.rows) }
        sheetRows[sheetIndex] = model.rows
        let data = try source.serializedWorkbook(sheets: sheetRows)
        pendingWorkbook = data
        return data
    }

    func didSave() {
        editBalance = 0
        undo.removeAllActions()
        guard let saved = pendingWorkbook else { return }
        for (index, rows) in sheetRows where source.sheets.indices.contains(index) {
            source.sheets[index] = TableSheet(name: source.sheets[index].name, rows: rows)
        }
        source.format = .workbook(saved)
        sheetRows = [:]
        pendingWorkbook = nil
    }

    func useUTF8Encoding() {
        guard !source.isWorkbook else { return }
        source.encoding = .utf8(byteOrderMark: false)
    }

    func reloadTask(from url: URL) -> ViewerReload {
        let isWorkbook = source.isWorkbook
        let delimiter = source.delimiter
        return { [weak self] in
            let fresh: TableSource
            if isWorkbook {
                fresh = try TableSource.spreadsheet(url: url)
            } else {
                let plan = FileLoadPlan.plan(fileSize: FileStamp.size(of: url) ?? 0, kind: .table(delimiter: nil))
                fresh = try TableSource.csv(url: url, delimiter: delimiter, plan: plan)
            }
            return { self?.replaceSource(with: fresh) }
        }
    }

    private func replaceSource(with fresh: TableSource) {
        source = fresh
        sheetRows = [:]
        pendingWorkbook = nil
        sheetIndex = min(sheetIndex, fresh.sheets.count - 1)
        replaceModel(rows: fresh.sheets[sheetIndex].rows)
        editBalance = 0
        undo.removeAllActions()
        rebuildSheetPopup()
    }

    func reveal(line: Int?) {
        guard let line, let displayRow = model.displayRow(of: line - 1) else { return }
        tableView.scrollRowToVisible(displayRow)
        tableView.selectRowIndexes(IndexSet(integer: displayRow), byExtendingSelection: false)
    }

    var zoomMode: ViewerZoomMode { .text }

    private var lineHeight: CGFloat { ceil(theme.font.ascender - theme.font.descender + theme.font.leading) }

    private var headerHeight: CGFloat { lineHeight + Layout.headerPadding }

    private func resize(from oldSize: CGFloat) {
        guard oldSize != theme.font.pointSize, oldSize > 0 else { return }
        let ratio = theme.font.pointSize / oldSize
        for column in tableView.tableColumns {
            if (column as? DataColumn)?.isRowNumber == true { column.minWidth *= ratio }
            column.width *= ratio
        }
        headerView.frame.size.height = headerHeight
        scrollView.tile()
    }

    func apply(theme: ViewerTheme) {
        let oldSize = self.theme.font.pointSize
        self.theme = theme
        styleGeneration += 1
        tableView.backgroundColor = theme.background
        tableView.gridColor = theme.divider
        scrollView.backgroundColor = theme.background
        headerView.fill = theme.chrome
        headerView.divider = theme.divider
        tableView.rowHeight = lineHeight + Layout.rowPadding
        resize(from: oldSize)
        for column in tableView.tableColumns {
            styleHeader(column)
        }
        headerView.needsDisplay = true
        tableView.enumerateAvailableRowViews { rowView, row in
            self.styleRowView(rowView, row: row)
        }
        tableView.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        model.order.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn as? DataColumn, model.isValid(displayRow: row) else { return nil }
        let identifier = column.isRowNumber ? Self.rowNumberIdentifier : Self.cellIdentifier
        let cell =
            tableView.makeView(withIdentifier: identifier, owner: nil) as? DataCellView
            ?? DataCellView(identifier: identifier)
        if cell.styleGeneration != styleGeneration {
            cell.styleGeneration = styleGeneration
            cell.field.font =
                column.isRowNumber
                ? .monospacedDigitSystemFont(ofSize: theme.font.pointSize * 0.85, weight: .regular) : theme.font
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
        let rowView =
            tableView.makeView(withIdentifier: Self.rowViewIdentifier, owner: nil) as? DataRowView
            ?? {
                let created = DataRowView()
                created.identifier = Self.rowViewIdentifier
                return created
            }()
        rowView.selectionColor = theme.selection
        return rowView
    }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        styleRowView(rowView, row: row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        refreshActiveCell()
    }

    private func isActiveCell(row: Int, column: DataColumn) -> Bool {
        !column.isRowNumber && column.dataIndex == activeColumn && tableView.selectedRow == row
            && tableView.selectedRowIndexes.count == 1
    }

    private func refreshActiveCell() {
        let rows = tableView.rows(in: tableView.visibleRect)
        guard rows.length > 0 else { return }
        for row in rows.location..<NSMaxRange(rows) {
            for (index, column) in tableView.tableColumns.enumerated() {
                guard let column = column as? DataColumn,
                    let cell = tableView.view(atColumn: index, row: row, makeIfNecessary: false) as? DataCellView
                else { continue }
                cell.isActive = isActiveCell(row: row, column: column)
            }
        }
    }

    private func tableColumnIndex(of dataColumn: Int) -> Int? {
        tableView.tableColumns.firstIndex { ($0 as? DataColumn)?.dataIndex == dataColumn }
    }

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
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        }
        activate(column: min(max(column, 0), model.columnCount - 1))
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard editing == nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        switch (event.keyCode, flags) {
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

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        if let descriptor = tableView.sortDescriptors.first, let key = descriptor.key, let column = Int(key) {
            model.sort = TableSort(column: column, ascending: descriptor.ascending)
        } else {
            model.sort = nil
        }
        headerView.needsDisplay = true
        recomputeOrder()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let row = tableView.clickedRow
        let column = dataColumn(at: tableView.clickedColumn)
        for item in menu.items {
            switch item.action {
            case #selector(copyRow): item.isEnabled = row >= 0
            case #selector(copyCellFromMenu): item.isEnabled = row >= 0 && column != nil
            case #selector(insertRowFromMenu): item.isEnabled = allowsStructuralEdits
            case #selector(deleteRowFromMenu): item.isEnabled = allowsStructuralEdits && row >= 0
            case #selector(insertColumnFromMenu): item.isEnabled = allowsStructuralEdits
            case #selector(deleteColumnFromMenu):
                item.isEnabled = allowsStructuralEdits && column != nil && model.columnCount > 1
            default: break
            }
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let editing, let field = control as? NSTextField, field !== filterField else { return false }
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
                tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
                tableView.scrollRowToVisible(next)
            }
        default:
            return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field !== filterField, let editing else { return }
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

    private func configureTable() {
        tableView.ownUndoManager = undo
        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = headerView
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.gridStyleMask = [.solidVerticalGridLineMask]
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.allowsColumnReordering = false
        tableView.allowsMultipleSelection = true
        tableView.style = .plain
        tableView.selectionHighlightStyle = .regular
        tableView.target = self
        tableView.onCopy = { [weak self] in
            guard let self else { return false }
            if let column = self.activeColumn, self.tableView.selectedRowIndexes.count == 1 {
                return self.copyCell(displayRow: self.tableView.selectedRow, column: column)
            }
            return self.copy(rows: Array(self.tableView.selectedRowIndexes))
        }
        tableView.onPaste = { [weak self] in self?.pasteAtActiveCell() ?? false }
        tableView.canPaste = { [weak self] in
            guard let self else { return false }
            return self.source.isEditable && self.tableView.selectedRowIndexes.count == 1
                && NSPasteboard.general.string(forType: .string) != nil
        }
        tableView.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        tableView.onPress = { [weak self] row, column in
            guard let self, row >= 0 else { return }
            self.activeColumn = self.dataColumn(at: column)
            DispatchQueue.main.async { [weak self] in self?.refreshActiveCell() }
        }
        tableView.doubleAction = #selector(editClickedCell)
        headerView.frame.size.height = headerHeight
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        let items: [(String, Selector)] = [
            (ViewerCopy.insertRowBelow, #selector(insertRowFromMenu)),
            (ViewerCopy.deleteRow, #selector(deleteRowFromMenu)),
            (ViewerCopy.copyRow, #selector(copyRow)), (ViewerCopy.copyCell, #selector(copyCellFromMenu)),
            (ViewerCopy.insertColumn, #selector(insertColumnFromMenu)),
            (ViewerCopy.deleteColumn, #selector(deleteColumnFromMenu)),
        ]
        for (index, (title, action)) in items.enumerated() {
            if index == 4 { menu.addItem(.separator()) }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        tableView.menu = menu
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
    }

    private func configureControls() {
        filterField.placeholderString = ViewerCopy.filterPlaceholder
        filterField.controlSize = ViewerControls.controlSize
        filterField.font = .systemFont(ofSize: ViewerControls.fontSize)
        filterField.sendsSearchStringImmediately = false
        filterField.target = self
        filterField.action = #selector(filterChanged)
        let preferredWidth = filterField.widthAnchor.constraint(equalToConstant: Layout.filterWidth)
        preferredWidth.priority = .defaultLow - 2
        NSLayoutConstraint.activate([
            preferredWidth,
            filterField.widthAnchor.constraint(greaterThanOrEqualToConstant: Layout.filterMinimumWidth),
            filterField.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.filterWidth),
        ])
        filterField.setContentCompressionResistancePriority(.defaultLow - 2, for: .horizontal)
        optionsButton.controlSize = ViewerControls.controlSize
        optionsButton.bezelStyle = .push
        optionsButton.isBordered = false
        optionsButton.imagePosition = .imageOnly
        let titleItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        titleItem.image = NSImage(
            systemSymbolName: "ellipsis.circle", accessibilityDescription: ViewerCopy.tableOptions)
        optionsButton.menu?.addItem(titleItem)
        let header = NSMenuItem(title: ViewerCopy.firstRowIsHeader, action: #selector(toggleHeader), keyEquivalent: "")
        header.target = self
        header.state = model.hasHeader ? .on : .off
        optionsButton.menu?.addItem(header)
        headerItem = header
        if allowsStructuralEdits {
            let ordered = NSMenuItem(
                title: ViewerCopy.saveInViewOrder, action: #selector(saveInViewOrder), keyEquivalent: "")
            ordered.target = self
            optionsButton.menu?.addItem(ordered)
        }
        optionsButton.toolTip = ViewerCopy.tableOptions
        sheetPopup.controlSize = ViewerControls.controlSize
        sheetPopup.font = .systemFont(ofSize: ViewerControls.fontSize)
        sheetPopup.target = self
        sheetPopup.action = #selector(selectSheet(_:))
        rebuildSheetPopup()
    }

    private func rebuildSheetPopup() {
        sheetPopup.removeAllItems()
        sheetPopup.addItems(withTitles: source.sheets.map(\.name))
        sheetPopup.selectItem(at: sheetIndex)
    }

    private func rebuildColumns(keepingWidths: Bool = true) {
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
        cell.titleFont = NSFontManager.shared.convert(theme.font, toHaveTrait: .boldFontMask)
        cell.sortKey = dataColumn.isRowNumber ? nil : String(dataColumn.dataIndex)
        cell.alignsRight = dataColumn.isRowNumber
    }

    private func styleRowView(_ rowView: NSTableRowView, row: Int) {
        rowView.backgroundColor =
            row % 2 == 1
            ? theme.background.blended(withFraction: 0.035, of: theme.foreground) ?? theme.background : theme.background
        (rowView as? DataRowView)?.selectionColor = theme.selection
    }

    private func dataColumn(at index: Int) -> Int? {
        guard index >= 0, index < tableView.tableColumns.count,
            let column = tableView.tableColumns[index] as? DataColumn, !column.isRowNumber
        else { return nil }
        return column.dataIndex
    }

    private func replaceModel(rows: [[String]], keepingWidths: Bool = true) {
        let hasHeader = model.hasHeader
        let sort = model.sort
        let filter = model.filterText
        model = TableModel(rows: rows, hasHeader: hasHeader)
        model.sort = sort.flatMap { $0.column < model.columnCount ? $0 : nil }
        model.filterText = filter
        orderGeneration += 1
        rebuildColumns(keepingWidths: keepingWidths)
        recomputeOrder()
    }

    private func recomputeOrder() {
        orderGeneration += 1
        let generation = orderGeneration
        orderCancellation?.cancel()
        orderCancellation = nil
        guard model.sort != nil || !model.filterText.isEmpty else {
            model.setOrder(Array(model.dataRows))
            reloadAfterOrderChange()
            return
        }
        let rows = model.rows
        let dataRows = model.dataRows
        let sort = model.sort
        let filter = model.filterText
        let cancellation = CancellationFlag()
        orderCancellation = cancellation
        queue.async { [weak self] in
            guard
                let order = TableModel.order(
                    rows: rows, dataRows: dataRows, sort: sort, filter: filter,
                    isCancelled: { cancellation.isCancelled })
            else { return }
            DispatchQueue.main.async {
                guard let self, self.orderGeneration == generation else { return }
                self.model.setOrder(order)
                self.reloadAfterOrderChange()
            }
        }
    }

    private func reloadAfterOrderChange() {
        tableView.reloadData()
        updateCount()
        host?.contentStateDidChange()
    }

    private func updateCount() {
        countLabel.stringValue = ViewerCopy.rowCount(visible: model.order.count, total: model.dataRowCount)
    }

    private func changed() {
        orderGeneration += 1
        editBalance += undo.isUndoing ? -1 : 1
        updateCount()
        host?.contentStateDidChange()
    }

    private func setCell(row: Int, column: Int, value: String) {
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

    private func insertRow(_ values: [String], at row: Int, displayPosition: Int) {
        model.insertRow(values, at: row, displayPosition: displayPosition)
        undo.registerUndo(withTarget: self) { $0.removeRow(row) }
        undo.setActionName(ViewerCopy.insertRowBelow)
        changed()
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: displayPosition), byExtendingSelection: false)
        tableView.scrollRowToVisible(displayPosition)
    }

    private func removeRow(_ row: Int) {
        guard let removed = model.removeRow(row) else { return }
        undo.registerUndo(withTarget: self) {
            $0.insertRow(removed.values, at: row, displayPosition: removed.displayPosition)
        }
        undo.setActionName(ViewerCopy.deleteRow)
        changed()
        tableView.reloadData()
    }

    private func insertColumn(_ values: [String]?, at column: Int) {
        model.insertColumn(values, at: column)
        undo.registerUndo(withTarget: self) { $0.removeColumn(column) }
        undo.setActionName(ViewerCopy.insertColumn)
        changed()
        rebuildColumns()
    }

    private func removeColumn(_ column: Int) {
        let values = model.removeColumn(column)
        undo.registerUndo(withTarget: self) { $0.insertColumn(values, at: column) }
        undo.setActionName(ViewerCopy.deleteColumn)
        changed()
        rebuildColumns()
    }

    private func replaceRows(_ rows: [[String]]) {
        let old = model.rows
        model.rows = rows
        model.sort = nil
        undo.registerUndo(withTarget: self) { $0.replaceRows(old) }
        undo.setActionName(ViewerCopy.saveInViewOrder)
        changed()
        rebuildColumns()
        recomputeOrder()
    }

    @objc private func editClickedCell() {
        guard let column = dataColumn(at: tableView.clickedColumn) else { return }
        beginEditing(displayRow: tableView.clickedRow, dataColumn: column)
    }

    private func beginEditing(displayRow row: Int, dataColumn column: Int) {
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

    @objc private func copyCellFromMenu() {
        guard let column = dataColumn(at: tableView.clickedColumn) else { return }
        copyCell(displayRow: tableView.clickedRow, column: column)
    }

    @discardableResult
    private func copyCell(displayRow row: Int, column: Int) -> Bool {
        guard model.isValid(displayRow: row), column < model.columnCount else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.value(row: model.order[row], column: column), forType: .string)
        return true
    }

    private func pasteAtActiveCell() -> Bool {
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

    @objc private func insertRowFromMenu() {
        guard allowsStructuralEdits else { return }
        let row = tableView.clickedRow
        let values = [String](repeating: "", count: max(model.columnCount, 1))
        guard model.isValid(displayRow: row) else {
            insertRow(values, at: model.rows.count, displayPosition: model.order.count)
            return
        }
        insertRow(values, at: model.order[row] + 1, displayPosition: row + 1)
    }

    @objc private func deleteRowFromMenu() {
        let row = tableView.clickedRow
        guard allowsStructuralEdits, model.isValid(displayRow: row) else { return }
        removeRow(model.order[row])
    }

    @objc private func copyRow() {
        let clicked = tableView.clickedRow
        let rows =
            clicked < 0 || tableView.selectedRowIndexes.contains(clicked)
            ? Array(tableView.selectedRowIndexes) : [clicked]
        copy(rows: rows)
    }

    @discardableResult
    private func copy(rows: [Int]) -> Bool {
        let lines = rows.filter { model.isValid(displayRow: $0) }.map { row in
            (0..<model.columnCount).map { model.displayValue(row, column: $0) }.joined(separator: "\t")
        }
        guard !lines.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        return true
    }

    func performFind(_ action: NSTextFinder.Action) -> Bool {
        guard action == .showFindInterface || action == .showReplaceInterface else { return false }
        view.window?.makeFirstResponder(filterField)
        return true
    }

    @objc private func insertColumnFromMenu() {
        guard allowsStructuralEdits else { return }
        let column = dataColumn(at: tableView.clickedColumn).map { $0 + 1 } ?? model.columnCount
        insertColumn(nil, at: column)
    }

    @objc private func deleteColumnFromMenu() {
        guard allowsStructuralEdits, let column = dataColumn(at: tableView.clickedColumn), model.columnCount > 1 else {
            return
        }
        removeColumn(column)
    }

    @objc private func filterChanged() {
        model.filterText = filterField.stringValue
        recomputeOrder()
    }

    @objc private func toggleHeader() {
        model.setHeader(!model.hasHeader)
        headerItem?.state = model.hasHeader ? .on : .off
        rebuildColumns()
        recomputeOrder()
    }

    @objc private func saveInViewOrder() {
        guard allowsStructuralEdits else { return }
        replaceRows(model.rowsInViewOrder())
        host?.saveRequested()
    }

    @objc private func selectSheet(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard source.sheets.indices.contains(index), index != sheetIndex else { return }
        if editing != nil { tableView.window?.makeFirstResponder(tableView) }
        if source.isWorkbook, model.rows != source.sheets[sheetIndex].rows || sheetRows[sheetIndex] != nil {
            sheetRows[sheetIndex] = model.rows
        }
        undo.removeAllActions()
        sheetIndex = index
        model.sort = nil
        activeColumn = nil
        replaceModel(rows: sheetRows[index] ?? source.sheets[index].rows, keepingWidths: false)
        host?.contentStateDidChange()
    }
}
