import AppKit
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
        static let tolerance: TimeInterval = 0.3
        static let refreshAfterTerminate: TimeInterval = 0.3
        static let inlinePortLimit = 1
        static let listedProcessLimit = 8
    }

    private enum Copy {
        static let filter = "Filtrar procesos o puertos"
        static let onlyTerminals = "En tus terminales"
        static let name = "Nombre"
        static let onlyListening = "Con puertos"
        static let onlyListeningToolTip = "Solo procesos con puertos en escucha (TCP o UDP)"
        static let unknown = "—"
        static let unknownToolTip = "macOS no deja medir este proceso (es de otro usuario o del sistema)"
        static let network = "Red"
        static let networkToolTip = "Tráfico de red (recibido + enviado)"
        static let cpu = "CPU"
        static let cpuToolTip = "Uso de CPU en %"
        static let memory = "Memoria"
        static let pid = "PID"
        static let terminate = "Terminar proceso"
        static let terminateApp = "Terminar la app"
        static let forceQuit = "Forzar cierre"
        static let copyPID = "Copiar PID"
        static let cancel = "Cancelar"
        static let terminateDetail = "Recibirá SIGTERM y podrá cerrar con orden."
        static let forceDetail = "Se cerrará de inmediato (SIGKILL) y perderá lo que no haya guardado."
        static let failure = "No se pudo cerrar el proceso"
        static let failureDetail = "Puede que ya no exista o que no tengas permiso para cerrarlo."
        static let terminalTooltip = "Proceso de una de tus terminales"

        static func count(_ value: Int) -> String { value == 1 ? "1 proceso" : "\(value) procesos" }
        static func confirmTerminate(_ name: String, _ pid: Int32) -> String { "¿Terminar «\(name)» (PID \(pid))?" }
        static func confirmForce(_ name: String, _ pid: Int32) -> String {
            "¿Forzar el cierre de «\(name)» (PID \(pid))?"
        }
        static func confirmTerminateApp(_ name: String) -> String { "¿Terminar la app «\(name)»?" }
        static func appDetail(_ processes: [ProcessEntry], total: Int) -> String {
            let listed = processes.prefix(Layout.listedProcessLimit).map { "\($0.name) (PID \($0.pid))" }
            let remaining = processes.count - listed.count
            let list = (listed + (remaining > 0 ? ["y \(remaining) más"] : [])).joined(separator: "\n")
            let scope =
                processes.count == total
                ? "Recibirán SIGTERM sus \(count(total)):"
                : "Recibirá SIGTERM su proceso principal; los demás (\(total - processes.count)) suelen cerrarse con él:"
            return scope + "\n" + list
        }
        static func groupToolTip(_ group: ProcessGroup) -> String {
            "\(group.bundle.path)\n\(count(group.members.count))"
        }
        static func portsToolTip(_ ports: [NetworkPort]) -> String {
            "En escucha: " + ProcessListModel.portList(ports, limit: ports.count)
        }
        static func trafficToolTip(received: Double, sent: Double) -> String {
            "↓ \(ByteFormat.rate(received))  ↑ \(ByteFormat.rate(sent))"
        }
    }

    private static let rowIdentifier = NSUserInterfaceItemIdentifier("processRow")
    private static let sortDefaultsKey = "terminal-h.processes.sort"

    private static let feed = SharedSampler(
        label: "terminal-h.sidebar.processes",
        schedule: .init(firstDelay: Layout.firstRefreshDelay, interval: Layout.interval, tolerance: Layout.tolerance),
        makeSource: { ProcessFeedSource() }, sample: { $0.sample() })

    private var palette: ThemePalette
    private let defaults: UserDefaults
    private let bundles = AppBundleCache()
    private let outline = NSOutlineView()
    private let icons = AppIconCache(size: PanelStyle.iconSize)
    private var filterField = NSSearchField()
    private let terminalsToggle = NSButton(checkboxWithTitle: Copy.onlyTerminals, target: nil, action: nil)
    private let listeningToggle = NSButton(checkboxWithTitle: Copy.onlyListening, target: nil, action: nil)
    private let countLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    private var isActive = false
    private var traffic: [Int32: ProcessTraffic] = [:]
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
        self.palette = palette
        self.defaults = defaults
        sort = defaults.string(forKey: Self.sortDefaultsKey).flatMap(ProcessSort.init(storageValue:)) ?? .standard
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        filterField = PanelStyle.searchField(placeholder: Copy.filter, target: self, action: #selector(filterChanged))
        for toggle in [terminalsToggle, listeningToggle] {
            toggle.target = self
            toggle.action = #selector(togglesChanged)
            toggle.controlSize = .regular
            toggle.font = PanelStyle.font(PanelStyle.secondaryFontSize + 0.5)
        }
        listeningToggle.toolTip = Copy.onlyListeningToolTip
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
        apply(palette: palette)
    }

    private func configureOutline() {
        PanelStyle.configure(outline, style: .plain)
        let columns: [(ProcessSortKey, String, CGFloat?)] = [
            (.name, Copy.name, nil), (.network, Copy.network, Layout.networkWidth), (.cpu, Copy.cpu, Layout.cpuWidth),
            (.memory, Copy.memory, Layout.memoryWidth), (.pid, Copy.pid, Layout.pidWidth),
        ]
        for (key, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
            column.title = title
            column.headerCell.font = PanelStyle.font(PanelStyle.secondaryFontSize, weight: .medium)
            column.headerCell.alignment = key == .name ? .left : .right
            column.headerToolTip =
                switch key {
                case .cpu: Copy.cpuToolTip
                case .network: Copy.networkToolTip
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
        self.palette = palette
        guard isViewLoaded else { return }
        countLabel.textColor = NSColor(panel: palette.muted)
        for (toggle, title) in [(terminalsToggle, Copy.onlyTerminals), (listeningToggle, Copy.onlyListening)] {
            toggle.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor(panel: palette.foreground),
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
        traffic = [:]
        Self.feed.subscribe(self) { [weak self] sample in self?.receive(sample) }
    }

    private func receive(_ sample: ProcessFeedSample) {
        guard isActive else { return }
        entries = sample.entries
        ports = sample.ports
        traffic = sample.traffic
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
            entries, ports: ports, traffic: traffic.mapValues(\.total), terminalPIDs: terminalPIDs, filter: filter,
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
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        } else {
            outline.deselectAll(nil)
        }
        let count = nodes.reduce(0) { $0 + $1.visibleProcessCount }
        countLabel.stringValue = String(count)
        countLabel.toolTip = Copy.count(count)
    }

    private func shape(of items: [ProcessItem]) -> [String] {
        items.flatMap { [$0.id] + $0.children.map(\.id) + ["/"] }
    }

    private func refreshChangedCells(previous: [String: ProcessNode]) {
        let visible = outline.rows(in: outline.visibleRect)
        for row in visible.lowerBound..<visible.upperBound {
            guard let item = outline.item(atRow: row) as? ProcessItem else { continue }
            let changed = previous[item.id].map { ProcessListModel.changedColumns(from: $0, to: item.node) }
            for (index, column) in outline.tableColumns.enumerated() {
                guard let key = ProcessSortKey(rawValue: column.identifier.rawValue),
                    changed?.contains(key) ?? true,
                    let cell = outline.view(atColumn: index, row: row, makeIfNecessary: false) as? ProcessCellView
                else { continue }
                fill(cell, item: item, key: key)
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

    @objc private func togglesChanged() {
        collapsedWhileFiltering.removeAll()
        rebuildItems()
    }

    private func clickedItem() -> ProcessItem? {
        let row = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
        return outline.item(atRow: row) as? ProcessItem
    }

    @objc private func terminateClicked(_ sender: NSMenuItem) {
        guard let row = sender.representedObject as? ProcessRowBox else { return }
        confirm(row.value.entry, force: false)
    }

    @objc private func forceQuitClicked(_ sender: NSMenuItem) {
        guard let row = sender.representedObject as? ProcessRowBox else { return }
        confirm(row.value.entry, force: true)
    }

    @objc private func copyPID(_ sender: NSMenuItem) {
        guard let row = sender.representedObject as? ProcessRowBox else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(row.value.entry.pid), forType: .string)
    }

    @objc private func terminateAppClicked(_ sender: NSMenuItem) {
        guard let group = sender.representedObject as? ProcessGroupBox else { return }
        let pids = Set(group.value.terminationPIDs)
        let targets = group.value.members.map(\.entry).filter { pids.contains($0.pid) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = Copy.confirmTerminateApp(group.value.bundle.name)
        alert.informativeText = Copy.appDetail(targets, total: group.value.members.count)
        alert.icon = icons.icon(for: group.value.bundle)
        let identities = targets.compactMap { ProcessControl.identity(of: $0.pid) }
        present(alert, confirmTitle: Copy.terminateApp) { [weak self] in
            self?.terminate(identities, force: false)
        }
    }

    private func confirm(_ entry: ProcessEntry, force: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText =
            force ? Copy.confirmForce(entry.name, entry.pid) : Copy.confirmTerminate(entry.name, entry.pid)
        alert.informativeText = force ? Copy.forceDetail : Copy.terminateDetail
        let identities = ProcessControl.identity(of: entry.pid).map { [$0] } ?? []
        present(alert, confirmTitle: force ? Copy.forceQuit : Copy.terminate) { [weak self] in
            self?.terminate(identities, force: force)
        }
    }

    private func present(_ alert: NSAlert, confirmTitle: String, onConfirm: @escaping () -> Void) {
        let action = alert.addButton(withTitle: confirmTitle)
        action.hasDestructiveAction = true
        alert.addButton(withTitle: Copy.cancel).keyEquivalent = "\u{1b}"
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            onConfirm()
        }
        if let window = view.window {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }

    private func terminate(_ identities: [ProcessIdentity], force: Bool) {
        let succeeded = identities.map { ProcessControl.terminate($0, force: force) }.contains(true)
        if succeeded {
            DispatchQueue.main.asyncAfter(deadline: .now() + Layout.refreshAfterTerminate) {
                Self.feed.sampleNow { $0.forcesPorts = true }
            }
            return
        }
        let alert = NSAlert()
        alert.messageText = Copy.failure
        alert.informativeText = Copy.failureDetail
        if let window = view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    fileprivate func cell(for item: ProcessItem, key: ProcessSortKey, identifier: NSUserInterfaceItemIdentifier)
        -> ProcessCellView
    {
        let cell =
            outline.makeView(withIdentifier: identifier, owner: nil) as? ProcessCellView
            ?? ProcessCellView(identifier: identifier, kind: key == .name ? .name : .numeric)
        fill(cell, item: item, key: key)
        return cell
    }

    private func fill(_ cell: ProcessCellView, item: ProcessItem, key: ProcessSortKey) {
        let previousToolTip = cell.toolTip
        cell.tone = .normal
        var toolTip: String?
        switch item.node {
        case .group(let group): toolTip = fill(cell, group: group, key: key)
        case .process(let row):
            toolTip = fill(cell, row: row, key: key, isChild: outline.parent(forItem: item) != nil)
        }
        if toolTip != previousToolTip { cell.toolTip = toolTip }
        cell.apply(palette: palette)
    }

    private func fill(_ cell: ProcessCellView, group: ProcessGroup, key: ProcessSortKey) -> String? {
        switch key {
        case .name:
            cell.label.stringValue = group.bundle.name
            cell.usesEmphasis = true
            cell.showsDot = group.isInTerminal
            cell.show(
                icon: icons.icon(for: group.bundle),
                ports: ProcessListModel.portList(group.ports, limit: Layout.inlinePortLimit),
                detail: String(group.members.count))
            return [Copy.groupToolTip(group), portsLine(group.ports)].compactMap { $0 }.joined(separator: "\n")
        case .network:
            return fillTraffic(cell, total: group.traffic, pids: group.members.map(\.entry.pid))
        case .cpu:
            cell.label.stringValue = SystemFormat.cpuPercent(group.cpu)
            cell.tone = UsageLevel.cpu(group.cpu)
        case .memory:
            cell.label.stringValue = ByteFormat.string(group.memory)
            cell.tone = UsageLevel.memory(group.memory)
        case .pid: cell.label.stringValue = group.mainPIDs.count == 1 ? String(group.mainPIDs[0]) : ""
        }
        return nil
    }

    private func fill(_ cell: ProcessCellView, row: ProcessRow, key: ProcessSortKey, isChild: Bool) -> String? {
        switch key {
        case .name:
            cell.label.stringValue = row.entry.name
            cell.usesEmphasis = false
            cell.showsDot = row.isInTerminal
            cell.show(
                icon: isChild ? nil : row.bundle.map { icons.icon(for: $0) },
                ports: ProcessListModel.portList(row.ports, limit: Layout.inlinePortLimit), detail: "")
            let origin = row.isInTerminal ? Copy.terminalTooltip : row.entry.path.isEmpty ? nil : row.entry.path
            let lines = [origin, portsLine(row.ports)].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .network:
            return fillTraffic(cell, total: row.traffic, pids: [row.entry.pid])
        case .cpu:
            cell.label.stringValue = row.entry.isMeasured ? SystemFormat.cpuPercent(row.entry.cpu) : Copy.unknown
            cell.tone = UsageLevel.cpu(row.entry.cpu)
            return row.entry.isMeasured ? nil : Copy.unknownToolTip
        case .memory:
            cell.label.stringValue = row.entry.isMeasured ? ByteFormat.string(row.entry.memory) : Copy.unknown
            cell.tone = UsageLevel.memory(row.entry.memory)
            return row.entry.isMeasured ? nil : Copy.unknownToolTip
        case .pid: cell.label.stringValue = String(row.entry.pid)
        }
        return nil
    }

    private func portsLine(_ ports: [NetworkPort]) -> String? {
        ports.isEmpty ? nil : Copy.portsToolTip(ports)
    }

    private func fillTraffic(_ cell: ProcessCellView, total: Double, pids: [Int32]) -> String? {
        cell.label.stringValue = ProcessListModel.trafficText(total)
        guard !cell.label.stringValue.isEmpty else { return nil }
        let parts = pids.compactMap { traffic[$0] }
        return Copy.trafficToolTip(
            received: parts.reduce(0) { $0 + $1.received }, sent: parts.reduce(0) { $0 + $1.sent })
    }
}

private final class ProcessItem: NSObject {
    let id: String
    var node: ProcessNode
    var children: [ProcessItem] = []

    init(id: String, node: ProcessNode) {
        self.id = id
        self.node = node
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? ProcessItem)?.id == id
    }

    override var hash: Int { id.hashValue }
}

private final class ProcessRowBox: NSObject {
    let value: ProcessRow

    init(_ value: ProcessRow) {
        self.value = value
    }
}

private final class ProcessGroupBox: NSObject {
    let value: ProcessGroup

    init(_ value: ProcessGroup) {
        self.value = value
    }
}

extension ProcessesPanelController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return items.count }
        return (item as? ProcessItem)?.children.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let children = (item as? ProcessItem)?.children ?? items
        return children.indices.contains(index) ? children[index] : ProcessItem(id: "", node: .group(.empty))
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
        return cell(for: item, key: key, identifier: tableColumn.identifier)
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let view =
            outlineView.makeView(withIdentifier: Self.rowIdentifier, owner: nil) as? PanelRowView ?? PanelRowView()
        view.identifier = Self.rowIdentifier
        view.palette = palette
        return view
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
            add(to: menu, Copy.terminateApp, #selector(terminateAppClicked(_:)), ProcessGroupBox(group))
        case .process(let row):
            let box = ProcessRowBox(row)
            add(to: menu, Copy.terminate, #selector(terminateClicked(_:)), box)
            add(to: menu, Copy.forceQuit, #selector(forceQuitClicked(_:)), box)
            menu.addItem(.separator())
            add(to: menu, Copy.copyPID, #selector(copyPID(_:)), box)
        }
    }

    private func add(to menu: NSMenu, _ title: String, _ action: Selector, _ object: NSObject) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = object
        menu.addItem(item)
    }
}

extension ProcessGroup {
    fileprivate static let empty = ProcessGroup(bundle: AppBundle(path: "", name: ""), members: [], children: [])
}
