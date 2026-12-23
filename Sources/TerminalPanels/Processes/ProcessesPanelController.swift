import AppKit
import InterfaceKit
import SystemProbe
import TerminalCore

final class ProcessesPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static var rowHeight: CGFloat { PanelStyle.scaled(25) }
        static var indentation: CGFloat { PanelStyle.scaled(12) }
        static var cpuWidth: CGFloat { PanelStyle.scaled(52) }
        static var memoryWidth: CGFloat { PanelStyle.scaled(60) }
        static var pidWidth: CGFloat { PanelStyle.scaled(48) }
        static var networkWidth: CGFloat { PanelStyle.scaled(58) }
        static var nameMinimumWidth: CGFloat { PanelStyle.scaled(60) }
        static var pidColumnMinimumWidth: CGFloat { PanelStyle.scaled(320) }
        static var networkColumnMinimumWidth: CGFloat { PanelStyle.scaled(260) }
        static let spacing: CGFloat = 8
        static let interval: TimeInterval = 2
        static let firstRefreshDelay: TimeInterval = 0.5
        static let refreshAfterTerminate: TimeInterval = 0.3
        static let tolerance: TimeInterval = 0.3
    }

    private static let sortDefaultsKey = "terminal-h.processes.sort"

    private static let feed = SharedSampler(
        label: "terminal-h.sidebar.processes",
        schedule: .init(firstDelay: Layout.firstRefreshDelay, interval: Layout.interval, tolerance: Layout.tolerance),
        makeSource: { ProcessFeedSource() }, sample: { $0.sample() })

    private let defaults: UserDefaults
    private let bundles = AppBundleCache()
    private let outline = NSOutlineView()
    private let renderer: ProcessCellRenderer
    private lazy var terminator = ProcessTerminator(
        window: { [weak self] in self?.view.window },
        onTerminate: {
            DispatchQueue.main.asyncAfter(deadline: .now() + Layout.refreshAfterTerminate) {
                Self.feed.sampleNow { $0.forcesPorts = true }
            }
        })
    private var filterField = NSSearchField()
    private let terminalsToggle = NSButton(
        checkboxWithTitle: ProcessesPanelCopy.onlyTerminals, target: nil, action: nil)
    private let listeningToggle = NSButton(
        checkboxWithTitle: ProcessesPanelCopy.onlyListening, target: nil, action: nil)
    private let countLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    private var isActive = false
    private var entries: [ProcessEntry] = []
    private var ports: [Int32: [NetworkPort]] = [:]
    private var terminalPIDs = Set<Int32>()
    private var terminalRoots: [Int32] = []
    private var items: [ProcessItem] = []
    private var itemsByID: [String: ProcessItem] = [:]
    private var expandedApps = Set<String>()
    private var collapsedWhileFiltering = Set<String>()
    private var isRestoringExpansion = false
    private var sort: ProcessSort

    init(palette: ThemePalette, defaults: UserDefaults = .standard) {
        renderer = ProcessCellRenderer(palette: palette)
        self.defaults = defaults
        sort = defaults.string(forKey: Self.sortDefaultsKey).flatMap(ProcessSort.init(storageValue:)) ?? .standard
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        filterField = PanelStyle.searchField(
            placeholder: ProcessesPanelCopy.filter, target: self, action: #selector(filterChanged))
        for toggle in [terminalsToggle, listeningToggle] {
            toggle.target = self
            toggle.action = #selector(filterChanged)
            toggle.controlSize = .regular
            toggle.font = PanelStyle.font(PanelStyle.secondaryFontSize + 0.5)
        }
        listeningToggle.toolTip = ProcessesPanelCopy.onlyListeningToolTip
        countLabel.alignment = .right
        let options = NSStackView(views: [terminalsToggle, listeningToggle, NSView(), countLabel])
        options.orientation = .horizontal
        options.spacing = Layout.spacing
        let controls = NSStackView(views: [filterField, options])
        controls.orientation = .vertical
        controls.alignment = .width
        controls.spacing = Layout.spacing
        controls.translatesAutoresizingMaskIntoConstraints = false
        configureOutline()
        let scroll = PanelStyle.scrollView(for: outline)
        let root = NSView()
        root.addSubview(controls)
        root.addSubview(scroll)
        let inset = PanelStyle.inset
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: Layout.spacing + 2),
            controls.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            controls.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            scroll.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: Layout.spacing),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        apply(palette: renderer.palette)
    }

    private func configureOutline() {
        PanelStyle.configure(outline, style: .plain)
        let columns: [(ProcessSortKey, String, CGFloat?)] = [
            (.name, ProcessesPanelCopy.name, nil), (.network, ProcessesPanelCopy.network, Layout.networkWidth),
            (.cpu, ProcessesPanelCopy.cpu, Layout.cpuWidth),
            (.memory, ProcessesPanelCopy.memory, Layout.memoryWidth), (.pid, ProcessesPanelCopy.pid, Layout.pidWidth),
        ]
        for (key, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
            column.title = title
            column.headerCell.font = PanelStyle.font(PanelStyle.secondaryFontSize, weight: .medium)
            column.headerCell.alignment = key == .name ? .left : .right
            column.headerToolTip =
                switch key {
                case .cpu: ProcessesPanelCopy.cpuToolTip
                case .network: ProcessesPanelCopy.networkToolTip
                default: nil
                }
            column.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: key.defaultAscending)
            column.minWidth = width ?? Layout.nameMinimumWidth
            if let width { column.width = width }
            column.resizingMask = []
            outline.addTableColumn(column)
        }
        outline.outlineTableColumn = column(.name)
        outline.indentationPerLevel = Layout.indentation
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .noColumnAutoresizing
        outline.rowHeight = Layout.rowHeight
        outline.allowsColumnReordering = false
        outline.sortDescriptors = [NSSortDescriptor(key: sort.key.rawValue, ascending: sort.ascending)]
        outline.dataSource = self
        outline.delegate = self
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let available = outline.enclosingScrollView?.contentView.bounds.width ?? view.bounds.width
        column(.pid)?.isHidden = available < Layout.pidColumnMinimumWidth
        column(.network)?.isHidden = available < Layout.networkColumnMinimumWidth
        guard let name = column(.name) else { return }
        let others = outline.tableColumns.filter { $0 !== name && !$0.isHidden }.reduce(0) { $0 + $1.width }
        let width = max(name.minWidth, available - others)
        if abs(name.width - width) > 0.5 { name.width = width }
    }

    private func column(_ key: ProcessSortKey) -> NSTableColumn? {
        outline.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(key.rawValue))
    }

    func update(_ context: SidebarContext) {
        guard context.terminalProcessIDs != terminalRoots else { return }
        terminalRoots = context.terminalProcessIDs
        terminalPIDs = ProcessListModel.terminalProcesses(roots: terminalRoots, in: entries)
        if isViewLoaded { rebuildItems() }
    }

    func apply(palette: ThemePalette) {
        renderer.palette = palette
        guard isViewLoaded else { return }
        countLabel.textColor = NSColor(palette.muted)
        for (toggle, title) in [
            (terminalsToggle, ProcessesPanelCopy.onlyTerminals), (listeningToggle, ProcessesPanelCopy.onlyListening),
        ] {
            toggle.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor(palette.foreground),
                    .font: PanelStyle.font(PanelStyle.secondaryFontSize + 0.5),
                ])
        }
        PanelStyle.recolorVisibleRows(of: outline, palette: palette)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard active else {
            Self.feed.unsubscribe(self)
            return
        }
        renderer.traffic = [:]
        Self.feed.subscribe(self) { [weak self] sample in self?.receive(sample) }
    }

    private func receive(_ sample: ProcessFeedSample) {
        guard isActive else { return }
        entries = sample.entries
        ports = sample.ports
        renderer.traffic = sample.traffic
        terminalPIDs = ProcessListModel.terminalProcesses(roots: terminalRoots, in: entries)
        rebuildItems()
    }

    private var isFiltering: Bool {
        listeningToggle.state == .on || !filterField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var filter: ProcessFilter {
        ProcessFilter(
            text: filterField.stringValue, onlyTerminals: terminalsToggle.state == .on,
            onlyListening: listeningToggle.state == .on)
    }

    private func rebuildItems() {
        let selectedID = (outline.item(atRow: outline.selectedRow) as? ProcessItem)?.id
        let nodes = ProcessListModel.nodes(
            entries, ports: ports, traffic: renderer.traffic.mapValues(\.total), terminalPIDs: terminalPIDs,
            filter: filter,
            sort: sort, bundles: bundles)
        let previousShape = shape(of: items)
        let previousNodes = itemsByID.mapValues(\.node)
        var reused: [String: ProcessItem] = [:]
        items = nodes.map { makeItem(for: $0, into: &reused) }
        itemsByID = reused
        if shape(of: items) == previousShape {
            refreshChangedCells(previous: previousNodes)
        } else {
            outline.reloadData()
            restoreExpansion()
        }
        if let selectedID, let item = itemsByID[selectedID], case let row = outline.row(forItem: item), row >= 0 {
            if outline.selectedRow != row {
                outline.select(row: row, scrolling: false)
            }
        } else {
            outline.deselectAll(nil)
        }
        let count = nodes.reduce(0) { $0 + $1.visibleProcessCount }
        countLabel.stringValue = String(count)
        countLabel.toolTip = ProcessesPanelCopy.count(count)
    }

    private func shape(of items: [ProcessItem]) -> [String] {
        items.flatMap { [$0.id] + $0.children.map(\.id) + ["/"] }
    }

    private func refreshChangedCells(previous: [String: ProcessNode]) {
        for row in outline.visibleRows {
            guard let item = outline.item(atRow: row) as? ProcessItem else { continue }
            let changed = previous[item.id].map { ProcessListModel.changedColumns(from: $0, to: item.node) }
            for (index, column) in outline.tableColumns.enumerated() {
                guard let key = ProcessSortKey(rawValue: column.identifier.rawValue),
                    changed?.contains(key) ?? true,
                    let cell = outline.view(atColumn: index, row: row, makeIfNecessary: false) as? ProcessCellView
                else { continue }
                fill(cell, with: item, key: key)
            }
        }
    }

    private func makeItem(for node: ProcessNode, into reused: inout [String: ProcessItem]) -> ProcessItem {
        let item = itemsByID[node.id] ?? ProcessItem(id: node.id, node: node)
        item.node = node
        if case .group(let group) = node {
            item.children = group.children.map { makeItem(for: .process($0), into: &reused) }
        } else {
            item.children = []
        }
        reused[node.id] = item
        return item
    }

    private func restoreExpansion() {
        isRestoringExpansion = true
        defer { isRestoringExpansion = false }
        for item in items {
            guard case .group(let group) = item.node else { continue }
            if shouldExpand(group) {
                outline.expandItem(item)
            } else {
                outline.collapseItem(item)
            }
        }
    }

    private func shouldExpand(_ group: ProcessGroup) -> Bool {
        let path = group.bundle.path
        guard isFiltering, group.children.count < group.members.count else { return expandedApps.contains(path) }
        return !collapsedWhileFiltering.contains(path)
    }

    @objc private func filterChanged() {
        collapsedWhileFiltering.removeAll()
        rebuildItems()
    }

    private func clickedItem() -> ProcessItem? {
        let row = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
        return outline.item(atRow: row) as? ProcessItem
    }

    private func fill(_ cell: ProcessCellView, with item: ProcessItem, key: ProcessSortKey) {
        renderer.fill(cell, with: item.node, key: key, isChild: outline.parent(forItem: item) != nil)
    }
}

extension ProcessesPanelController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return items.count }
        return (item as? ProcessItem)?.children.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let children = (item as? ProcessItem)?.children ?? items
        return children.indices.contains(index) ? children[index] : ProcessItem.empty
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let item = item as? ProcessItem, case .group = item.node else { return false }
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = outlineView.sortDescriptors.first, let key = descriptor.key.flatMap(ProcessSortKey.init)
        else { return }
        sort = ProcessSort(key: key, ascending: descriptor.ascending)
        defaults.set(sort.storageValue, forKey: Self.sortDefaultsKey)
        rebuildItems()
    }
}

extension ProcessesPanelController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let tableColumn, let item = item as? ProcessItem,
            let key = ProcessSortKey(rawValue: tableColumn.identifier.rawValue)
        else { return nil }
        let cell = outlineView.reuse(tableColumn.identifier) {
            ProcessCellView(identifier: tableColumn.identifier, kind: key == .name ? .name : .numeric)
        }
        fill(cell, with: item, key: key)
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        PanelRowView.reused(in: outlineView, palette: renderer.palette)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        recordExpansion(notification, expanded: true)
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        recordExpansion(notification, expanded: false)
    }

    private func recordExpansion(_ notification: Notification, expanded: Bool) {
        guard !isRestoringExpansion, let item = notification.userInfo?["NSObject"] as? ProcessItem,
            case .group(let group) = item.node
        else { return }
        let path = group.bundle.path
        if isFiltering, group.children.count < group.members.count {
            if expanded { collapsedWhileFiltering.remove(path) } else { collapsedWhileFiltering.insert(path) }
            return
        }
        if expanded { expandedApps.insert(path) } else { expandedApps.remove(path) }
    }
}

extension ProcessesPanelController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = clickedItem() else { return }
        switch item.node {
        case .group(let group):
            menu.add(ProcessesPanelCopy.terminateApp) { [weak self] in
                guard let self else { return }
                self.terminator.confirm(group, icon: self.renderer.icons.icon(for: group.bundle))
            }
        case .process(let row):
            menu.add(ProcessesPanelCopy.terminate) { [weak self] in
                self?.terminator.confirm(row.entry, force: false)
            }
            menu.add(ProcessesPanelCopy.forceQuit) { [weak self] in self?.terminator.confirm(row.entry, force: true) }
            menu.addItem(.separator())
            menu.add(ProcessesPanelCopy.copyPID) { NSPasteboard.general.put(String(row.entry.pid)) }
        }
    }
}
