import AppKit
import SystemProbe
import TerminalCore

final class ProcessesPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static var rowHeight: CGFloat { PanelStyle.scaled(22) }
        static var indentation: CGFloat { PanelStyle.scaled(12) }
        static var cpuWidth: CGFloat { PanelStyle.scaled(52) }
        static var memoryWidth: CGFloat { PanelStyle.scaled(60) }
        static var pidWidth: CGFloat { PanelStyle.scaled(48) }
        static var portsWidth: CGFloat { PanelStyle.scaled(64) }
        static var nameMinimumWidth: CGFloat { PanelStyle.scaled(60) }
        static var pidColumnMinimumWidth: CGFloat { PanelStyle.scaled(320) }
        static var portsColumnMinimumWidth: CGFloat { PanelStyle.scaled(340) }
        static let spacing: CGFloat = 6
        static let interval: TimeInterval = 2
        static let portInterval: TimeInterval = 5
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
        static let ports = "Puertos"
        static let portsToolTip = "Puertos TCP en escucha"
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
        static func portsToolTip(_ ports: [UInt16]) -> String {
            "En escucha: " + ProcessListModel.portList(ports, limit: ports.count)
        }
    }

    private static let rowIdentifier = NSUserInterfaceItemIdentifier("processRow")

    private var palette: ThemePalette
    private let sampler = ProcessSampler()
    private let samplingQueue = DispatchQueue(label: "terminal-h.sidebar.processes", qos: .utility)
    private let outline = NSOutlineView()
    private let icons = AppIconCache(size: PanelStyle.iconSize)
    private var filterField = NSSearchField()
    private let terminalsToggle = NSButton(checkboxWithTitle: Copy.onlyTerminals, target: nil, action: nil)
    private let countLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    private var timer: Timer?
    private var isActive = false
    private var isSampling = false
    private var lastPortSample: TimeInterval?
    private var entries: [ProcessEntry] = []
    private var ports: [Int32: [UInt16]] = [:]
    private var terminalPIDs = Set<Int32>()
    private var terminalRoots: [Int32] = []
    private var items: [ProcessItem] = []
    private var itemsByID: [String: ProcessItem] = [:]
    private var expandedApps = Set<String>()
    private var collapsedWhileFiltering = Set<String>()
    private var isRestoringExpansion = false
    private var showsPortsColumn = false
    private var sort = ProcessSort.standard

    init(palette: ThemePalette) {
        self.palette = palette
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        filterField = PanelStyle.searchField(placeholder: Copy.filter, target: self, action: #selector(filterChanged))
        terminalsToggle.target = self
        terminalsToggle.action = #selector(terminalsToggled)
        terminalsToggle.controlSize = .small
        terminalsToggle.font = PanelStyle.font(PanelStyle.secondaryFontSize + 0.5)
        countLabel.alignment = .right
        let options = NSStackView(views: [terminalsToggle, NSView(), countLabel])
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
            (.name, Copy.name, nil), (.ports, Copy.ports, Layout.portsWidth), (.cpu, Copy.cpu, Layout.cpuWidth),
            (.memory, Copy.memory, Layout.memoryWidth), (.pid, Copy.pid, Layout.pidWidth),
        ]
        for (key, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
            column.title = title
            column.headerCell.font = PanelStyle.font(PanelStyle.secondaryFontSize, weight: .medium)
            column.headerCell.alignment = key == .name || key == .ports ? .left : .right
            column.headerToolTip =
                switch key {
                case .cpu: Copy.cpuToolTip
                case .ports: Copy.portsToolTip
                default: nil
                }
            column.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: key.defaultAscending)
            column.minWidth = width ?? Layout.nameMinimumWidth
            if let width { column.width = width }
            column.resizingMask = []
            outline.addTableColumn(column)
        }
        outline.outlineTableColumn = column(.name)
        column(.ports)?.isHidden = true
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
        let portsVisible = available >= Layout.portsColumnMinimumWidth
        if portsVisible != showsPortsColumn {
            showsPortsColumn = portsVisible
            column(.ports)?.isHidden = !portsVisible
            reloadNameColumn()
        }
        guard let name = column(.name) else { return }
        let others = outline.tableColumns.filter { $0 !== name && !$0.isHidden }.reduce(0) { $0 + $1.width }
        let width = max(name.minWidth, available - others)
        if abs(name.width - width) > 0.5 { name.width = width }
    }

    private func column(_ key: ProcessSortKey) -> NSTableColumn? {
        outline.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(key.rawValue))
    }

    private func reloadNameColumn() {
        guard outline.numberOfRows > 0, let index = outline.tableColumns.firstIndex(where: { $0 === column(.name) })
        else { return }
        outline.reloadData(
            forRowIndexes: IndexSet(integersIn: 0..<outline.numberOfRows), columnIndexes: IndexSet(integer: index))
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
        terminalsToggle.attributedTitle = NSAttributedString(
            string: Copy.onlyTerminals,
            attributes: [
                .foregroundColor: NSColor(panel: palette.foreground),
                .font: PanelStyle.font(PanelStyle.secondaryFontSize + 0.5),
            ])
        PanelStyle.recolorVisibleRows(of: outline, palette: palette)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        timer?.invalidate()
        timer = nil
        guard active else { return }
        requestSample()
        schedule(after: Layout.firstRefreshDelay)
    }

    private func schedule(after delay: TimeInterval) {
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                self.requestSample()
                self.schedule(after: Layout.interval)
            }
        }
        timer.tolerance = Layout.tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func requestSample(forcingPorts: Bool = false) {
        guard isActive, !isSampling else { return }
        isSampling = true
        let sampler = sampler
        let roots = terminalRoots
        let now = ProcessInfo.processInfo.systemUptime
        let probesPorts = forcingPorts || lastPortSample.map { now - $0 >= Layout.portInterval } ?? true
        if probesPorts { lastPortSample = now }
        samplingQueue.async { [weak self] in
            let entries = sampler.sample()
            let marked = ProcessListModel.terminalProcesses(roots: roots, in: entries)
            let user = getuid()
            let ports =
                probesPorts
                ? ListeningPortProbe.listeningPorts(of: entries.filter { $0.uid == user }.map(\.pid)) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.isSampling = false
                self.entries = entries
                if let ports { self.ports = ports }
                self.terminalPIDs =
                    roots == self.terminalRoots
                    ? marked : ProcessListModel.terminalProcesses(roots: self.terminalRoots, in: entries)
                self.rebuildItems()
            }
        }
    }

    private var isFiltering: Bool {
        !filterField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func rebuildItems() {
        let selectedID = (outline.item(atRow: outline.selectedRow) as? ProcessItem)?.id
        let nodes = ProcessListModel.nodes(
            entries, ports: ports, terminalPIDs: terminalPIDs, filter: filterField.stringValue,
            onlyTerminals: terminalsToggle.state == .on, sort: sort)
        var reused: [String: ProcessItem] = [:]
        items = nodes.map { makeItem(for: $0, into: &reused) }
        itemsByID = reused
        outline.reloadData()
        restoreExpansion()
        if let selectedID, let item = itemsByID[selectedID], case let row = outline.row(forItem: item), row >= 0 {
            outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            outline.deselectAll(nil)
        }
        let count = nodes.reduce(0) { $0 + $1.visibleProcessCount }
        countLabel.stringValue = String(count)
        countLabel.toolTip = Copy.count(count)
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

    @objc private func terminalsToggled() {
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
        present(alert, confirmTitle: Copy.terminateApp) { [weak self] in
            self?.terminate(targets.map(\.pid), force: false)
        }
    }

    private func confirm(_ entry: ProcessEntry, force: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText =
            force ? Copy.confirmForce(entry.name, entry.pid) : Copy.confirmTerminate(entry.name, entry.pid)
        alert.informativeText = force ? Copy.forceDetail : Copy.terminateDetail
        present(alert, confirmTitle: force ? Copy.forceQuit : Copy.terminate) { [weak self] in
            self?.terminate([entry.pid], force: force)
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

    private func terminate(_ pids: [Int32], force: Bool) {
        let succeeded = pids.map { ProcessControl.terminate($0, force: force) }.contains(true)
        if succeeded {
            DispatchQueue.main.asyncAfter(deadline: .now() + Layout.refreshAfterTerminate) { [weak self] in
                self?.requestSample(forcingPorts: true)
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
        let kind: ProcessCellView.Kind =
            switch key {
            case .name: .name
            case .ports: .ports
            case .cpu, .memory, .pid: .numeric
            }
        let cell =
            outline.makeView(withIdentifier: identifier, owner: nil) as? ProcessCellView
            ?? ProcessCellView(identifier: identifier, kind: kind)
        switch item.node {
        case .group(let group): fill(cell, group: group, key: key)
        case .process(let row): fill(cell, row: row, key: key, isChild: outline.parent(forItem: item) != nil)
        }
        cell.apply(palette: palette)
        return cell
    }

    private func fill(_ cell: ProcessCellView, group: ProcessGroup, key: ProcessSortKey) {
        cell.toolTip = nil
        switch key {
        case .name:
            cell.label.stringValue = group.bundle.name
            cell.usesEmphasis = true
            cell.showsDot = group.isInTerminal
            let inlinePorts =
                showsPortsColumn ? "" : ProcessListModel.portList(group.ports, limit: Layout.inlinePortLimit)
            let detail = [inlinePorts, String(group.members.count)].filter { !$0.isEmpty }.joined(separator: "  ")
            cell.show(icon: icons.icon(for: group.bundle), detail: detail)
            cell.toolTip = Copy.groupToolTip(group)
        case .ports: fillPorts(cell, group.ports)
        case .cpu: cell.label.stringValue = SystemFormat.cpuPercent(group.cpu)
        case .memory: cell.label.stringValue = ByteFormat.string(group.memory)
        case .pid: cell.label.stringValue = group.mainPIDs.count == 1 ? String(group.mainPIDs[0]) : ""
        }
    }

    private func fill(_ cell: ProcessCellView, row: ProcessRow, key: ProcessSortKey, isChild: Bool) {
        cell.toolTip = nil
        switch key {
        case .name:
            cell.label.stringValue = row.entry.name
            cell.usesEmphasis = false
            cell.showsDot = row.isInTerminal
            let icon = isChild ? nil : row.bundle.map { icons.icon(for: $0) }
            let detail = showsPortsColumn ? "" : ProcessListModel.portList(row.ports, limit: Layout.inlinePortLimit)
            cell.show(icon: icon, detail: detail)
            cell.toolTip = row.isInTerminal ? Copy.terminalTooltip : row.entry.path.isEmpty ? nil : row.entry.path
        case .ports: fillPorts(cell, row.ports)
        case .cpu: cell.label.stringValue = SystemFormat.cpuPercent(row.entry.cpu)
        case .memory: cell.label.stringValue = ByteFormat.string(row.entry.memory)
        case .pid: cell.label.stringValue = String(row.entry.pid)
        }
    }

    private func fillPorts(_ cell: ProcessCellView, _ ports: [UInt16]) {
        cell.label.stringValue = ProcessListModel.portList(ports)
        cell.toolTip = ports.isEmpty ? nil : Copy.portsToolTip(ports)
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
