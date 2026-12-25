import AppKit
import InterfaceKit
import TerminalCore

final class TableViewer: NSObject, ViewerContent {
    let view: NSView
    let scrollView = NSScrollView()
    let tableView = DataTableView()
    let headerView = DataHeaderView()
    let undo = UndoManager()
    let ordering = TableOrdering()
    let copyBlink = CopyBlink()
    private(set) weak var host: ViewerHost?
    private(set) var source: TableSource
    private(set) var theme: ViewerTheme
    var model: TableModel
    var activeColumn: Int?
    var editing: (row: Int, column: Int, original: String)?
    var editBalance = 0
    var styleGeneration = 0
    private let toolbar: TableToolbar
    private let readOnlyLabel = ViewerControls.label(ViewerCopy.readOnly)
    private var sheetIndex = 0
    private var sheetRows: [Int: [[String]]] = [:]
    private var pendingWorkbook: Data?

    init(source: TableSource, theme: ViewerTheme, host: ViewerHost) {
        self.source = source
        self.theme = theme
        self.host = host
        model = TableModel(rows: source.sheets.first?.rows ?? [], hasHeader: true)
        toolbar = TableToolbar(allowsStructuralEdits: source.isEditable && !source.isWorkbook)
        view = scrollView
        super.init()
        configureTable()
        configureToolbar()
        styleTable(resizingFrom: theme.font.pointSize)
        rebuildColumns()
    }

    var accessoryViews: [NSView] {
        var views: [NSView] = []
        if source.sheets.count > 1 { views.append(toolbar.sheetPopup) }
        if !source.isEditable { views.append(readOnlyLabel) }
        views += [toolbar.countLabel, toolbar.filterField, toolbar.optionsButton]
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

    var allowsStructuralEdits: Bool { source.isEditable && !source.isWorkbook }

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
        showSheets()
    }

    func reveal(line: Int?) {
        guard let line, let displayRow = model.displayRow(of: line - 1) else { return }
        tableView.select(row: displayRow)
    }

    var zoomsText: Bool { true }

    func apply(theme: ViewerTheme) {
        let oldSize = self.theme.font.pointSize
        self.theme = theme
        styleTable(resizingFrom: oldSize)
    }

    func performFind(_ action: NSTextFinder.Action) -> Bool {
        guard action == .showFindInterface || action == .showReplaceInterface else { return false }
        view.window?.makeFirstResponder(toolbar.filterField)
        return true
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
            guard let self, self.copySelection() else { return false }
            self.copyBlink.start()
            return true
        }
        copyBlink.onChange = { [weak self] in self?.refreshRowSelection() }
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
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        tableView.menu = menu
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
    }

    private func configureToolbar() {
        toolbar.onFilter = { [weak self] text in
            self?.model.filterText = text
            self?.recomputeOrder()
        }
        toolbar.onToggleHeader = { [weak self] in self?.toggleHeader() }
        toolbar.onSaveInViewOrder = { [weak self] in self?.saveInViewOrder() }
        toolbar.onSelectSheet = { [weak self] index in self?.selectSheet(index) }
        toolbar.show(hasHeader: model.hasHeader)
        showSheets()
    }

    private func showSheets() { toolbar.show(sheets: source.sheets.map(\.name), selected: sheetIndex) }

    private func replaceModel(rows: [[String]], keepingWidths: Bool = true) {
        let hasHeader = model.hasHeader
        let sort = model.sort
        let filter = model.filterText
        model = TableModel(rows: rows, hasHeader: hasHeader)
        model.sort = sort.flatMap { $0.column < model.columnCount ? $0 : nil }
        model.filterText = filter
        rebuildColumns(keepingWidths: keepingWidths)
        recomputeOrder()
    }

    func recomputeOrder() {
        ordering.compute(for: model) { [weak self] order in
            guard let self else { return }
            self.model.setOrder(order)
            self.tableView.reloadData()
            self.updateCount()
            self.host?.contentStateDidChange()
        }
    }

    func updateCount() {
        toolbar.countLabel.stringValue = ViewerCopy.rowCount(visible: model.order.count, total: model.dataRowCount)
    }

    @objc private func editClickedCell() {
        guard let column = dataColumn(at: tableView.clickedColumn) else { return }
        beginEditing(displayRow: tableView.clickedRow, dataColumn: column)
    }

    private func toggleHeader() {
        model.setHeader(!model.hasHeader)
        toolbar.show(hasHeader: model.hasHeader)
        rebuildColumns()
        recomputeOrder()
    }

    private func saveInViewOrder() {
        guard allowsStructuralEdits else { return }
        replaceRows(model.rowsInViewOrder())
        host?.saveRequested()
    }

    private func selectSheet(_ index: Int) {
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
