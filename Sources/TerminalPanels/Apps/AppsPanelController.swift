import AppKit
import SystemProbe
import TerminalCore

final class AppsPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static var headerHeight: CGFloat { PanelStyle.scaled(26) }
        static var rowHeight: CGFloat { PanelStyle.scaled(34) }
        static var iconSize: CGFloat { PanelStyle.scaled(24) }
        static let symbolSize: CGFloat = 14
        static let spacing: CGFloat = 6
        static let horizontalInset: CGFloat = 10
    }

    private enum Timing {
        static let rescanDelay: TimeInterval = 1
        static let minimumRescanInterval: TimeInterval = 5
    }

    private enum Copy {
        static let filter = "Filtrar apps y paquetes"
        static let loading = "Buscando apps…"
        static let noResults = "Sin resultados"
        static let applications = "APLICACIONES"
        static let homebrew = "HOMEBREW"
        static let open = "Abrir"
        static let reveal = "Mostrar en Finder"
        static let formula = "fórmula"
        static let cask = "cask"
        static let package = "Paquete"

        static func copy(_ command: String) -> String { "Copiar «\(command)»" }
    }

    private static let headerIdentifier = NSUserInterfaceItemIdentifier("appsHeader")
    private static let itemIdentifier = NSUserInterfaceItemIdentifier("appsItem")
    private static let rowIdentifier = NSUserInterfaceItemIdentifier("appsRow")

    private var palette: ThemePalette
    private let table = NSTableView()
    private var filterField = NSSearchField()
    private let statusLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize))
    private let scanQueue = DispatchQueue(label: "terminal-h.sidebar.apps", qos: .utility)
    private let sizeQueue = DispatchQueue(label: "terminal-h.sidebar.apps.sizes", qos: .utility)
    private var apps: [InstalledApp] = []
    private var packages: [BrewPackage] = []
    private var rows: [AppListRow] = []
    private var pendingScans = 0
    private var didStartScan = false
    private var isActive = false
    private var scanGeneration = 0
    private var lastScan: Date?
    private var watcher: FileSystemWatcher?
    private var rescanWork: DispatchWorkItem?
    private var sizes: [String: UInt64] = [:]
    private var pendingSizes = Set<String>()
    private var icons: [String: NSImage] = [:]

    init(palette: ThemePalette) {
        self.palette = palette
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        filterField = PanelStyle.searchField(placeholder: Copy.filter, target: self, action: #selector(filterChanged))
        PanelStyle.configure(table)
        let column = NSTableColumn(identifier: Self.itemIdentifier)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.floatsGroupRows = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
        let scroll = PanelStyle.scrollView(for: table)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        [filterField, scroll, statusLabel].forEach(root.addSubview)
        let inset = PanelStyle.inset
        NSLayoutConstraint.activate([
            filterField.topAnchor.constraint(equalTo: root.topAnchor, constant: Layout.spacing + 2),
            filterField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            filterField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            scroll.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: Layout.spacing),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: Layout.headerHeight * 2),
        ])
        view = root
        apply(palette: palette)
        renderStatus()
    }

    func update(_ context: SidebarContext) {}

    func apply(palette: ThemePalette) {
        self.palette = palette
        guard isViewLoaded else { return }
        statusLabel.textColor = NSColor(panel: palette.muted)
        PanelStyle.recolorVisibleRows(of: table, palette: palette)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard active else {
            watcher?.stop()
            watcher = nil
            rescanWork?.cancel()
            rescanWork = nil
            return
        }
        startWatching()
        if let lastScan, Date().timeIntervalSince(lastScan) < Timing.minimumRescanInterval { return }
        scan()
    }

    private static var watchedDirectories: [String] {
        let applications = AppInventory.defaultDirectories.map(\.path).filter {
            FileManager.default.fileExists(atPath: $0)
        }
        let brew = HomebrewInventory.executable().map { HomebrewInventory.installDirectories(executable: $0) } ?? []
        return applications + brew
    }

    private func startWatching() {
        guard watcher == nil else { return }
        watcher = FileSystemWatcher(paths: Self.watchedDirectories) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRescan() }
        }
    }

    private func scheduleRescan() {
        rescanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            self.scan()
        }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Timing.rescanDelay, execute: work)
    }

    private func scan() {
        didStartScan = true
        scanGeneration += 1
        let generation = scanGeneration
        lastScan = Date()
        pendingScans = 2
        renderStatus()
        scanQueue.async { [weak self] in
            let found = AppInventory.scan(AppInventory.defaultDirectories)
            DispatchQueue.main.async { self?.finishScan(generation) { $0.replaceApps(with: found) } }
        }
        scanQueue.async { [weak self] in
            let found = HomebrewInventory.executable() == nil ? [] : HomebrewInventory.list()
            DispatchQueue.main.async { self?.finishScan(generation) { $0.packages = found } }
        }
    }

    private func finishScan(_ generation: Int, _ store: (AppsPanelController) -> Void) {
        guard generation == scanGeneration else { return }
        store(self)
        pendingScans -= 1
        rebuildRows()
    }

    private func replaceApps(with found: [InstalledApp]) {
        let known = Dictionary(apps.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let unchanged = Set(found.filter { known[$0.path] == $0 }.map(\.path))
        sizes = sizes.filter { unchanged.contains($0.key) }
        apps = found
    }

    private func rebuildRows() {
        let rebuilt = AppListModel.rows(apps: apps, packages: packages, filter: filterField.stringValue)
        if rebuilt != rows {
            rows = rebuilt
            table.reloadData()
        }
        renderStatus()
    }

    private func renderStatus() {
        let message: String? =
            if !rows.isEmpty {
                nil
            } else if pendingScans > 0 || !didStartScan {
                Copy.loading
            } else {
                Copy.noResults
            }
        statusLabel.stringValue = message ?? ""
        statusLabel.isHidden = message == nil
    }

    @objc private func filterChanged() {
        rebuildRows()
    }

    @objc private func doubleClicked() {
        guard rows.indices.contains(table.clickedRow), case .app(let app) = rows[table.clickedRow] else { return }
        reveal(app)
    }

    private func reveal(_ app: InstalledApp) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
    }

    @objc private func openApp(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration()
        ) { _, _ in }
    }

    @objc private func revealApp(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func copyCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    private func icon(for app: InstalledApp) -> NSImage {
        if let cached = icons[app.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        image.size = NSSize(width: Layout.iconSize, height: Layout.iconSize)
        icons[app.path] = image
        return image
    }

    private func sizeText(for app: InstalledApp) -> String? {
        if let size = sizes[app.path] { return ByteFormat.string(size) }
        requestSize(app.path)
        return nil
    }

    private func requestSize(_ path: String) {
        guard pendingSizes.insert(path).inserted else { return }
        sizeQueue.async { [weak self] in
            let size = AppInventory.size(of: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingSizes.remove(path)
                self.sizes[path] = size
                self.reloadVisibleRow(path: path)
            }
        }
    }

    private func reloadVisibleRow(path: String) {
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        for index in visible.location..<(visible.location + visible.length) where rows.indices.contains(index) {
            if case .app(let app) = rows[index], app.path == path {
                table.reloadData(forRowIndexes: IndexSet(integer: index), columnIndexes: IndexSet(integer: 0))
                return
            }
        }
    }
}

extension AppsPanelController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }
}

extension AppsPanelController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        rows.indices.contains(row) && rows[row].isHeader
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows.indices.contains(row) && rows[row].isHeader ? Layout.headerHeight : Layout.rowHeight
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        rows.indices.contains(row) && !rows[row].isHeader
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .header(let group, let count):
            let cell =
                tableView.makeView(withIdentifier: Self.headerIdentifier, owner: nil) as? GroupHeaderCellView
                ?? GroupHeaderCellView(identifier: Self.headerIdentifier)
            cell.titleLabel.stringValue = group == .applications ? Copy.applications : Copy.homebrew
            cell.countLabel.stringValue = String(count)
            cell.apply(palette: palette)
            return cell
        case .app(let app):
            let cell = itemCell(in: tableView)
            cell.icon.imageScaling = .scaleProportionallyUpOrDown
            cell.icon.image = icon(for: app)
            cell.title.stringValue = app.name
            cell.subtitle.stringValue = [app.version, sizeText(for: app)].compactMap { $0 }.joined(separator: " · ")
            cell.toolTip = app.path
            cell.apply(palette: palette)
            return cell
        case .brew(let package):
            let cell = itemCell(in: tableView)
            cell.icon.imageScaling = .scaleNone
            cell.icon.image = PanelStyle.symbol(
                package.isCask ? "macwindow" : "shippingbox", description: Copy.package, pointSize: Layout.symbolSize)
            cell.title.stringValue = package.name
            cell.subtitle.stringValue = "\(package.version) · \(package.isCask ? Copy.cask : Copy.formula)"
            cell.toolTip = nil
            cell.apply(palette: palette)
            return cell
        }
    }

    private func itemCell(in tableView: NSTableView) -> IconTextCellView {
        tableView.makeView(withIdentifier: Self.itemIdentifier, owner: nil) as? IconTextCellView
            ?? IconTextCellView(identifier: Self.itemIdentifier, iconSize: Layout.iconSize, showsSubtitle: true)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = tableView.makeView(withIdentifier: Self.rowIdentifier, owner: nil) as? PanelRowView ?? PanelRowView()
        view.identifier = Self.rowIdentifier
        view.palette = palette
        return view
    }
}

extension AppsPanelController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let index = table.clickedRow
        guard rows.indices.contains(index) else { return }
        switch rows[index] {
        case .header: return
        case .app(let app):
            for (title, action) in [(Copy.open, #selector(openApp(_:))), (Copy.reveal, #selector(revealApp(_:)))] {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = app.path
                menu.addItem(item)
            }
        case .brew(let package):
            let command = AppListModel.upgradeCommand(for: package)
            let item = NSMenuItem(title: Copy.copy(command), action: #selector(copyCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = command
            menu.addItem(item)
        }
    }
}
