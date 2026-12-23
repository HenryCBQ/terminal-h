import AppKit
import SystemProbe
import TerminalCore

final class FilesPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static var rowHeight: CGFloat { PanelStyle.scaled(27) }
        static var indentation: CGFloat { PanelStyle.scaled(12) }
        static var headerHeight: CGFloat { PanelStyle.scaled(40) }
        static var buttonSize: CGFloat { PanelStyle.scaled(26) }
        static let folderSymbolSize: CGFloat = 14
        static let spacing: CGFloat = 8
        static let gitDelay: TimeInterval = 1
        static let nameFieldSize = NSSize(width: 260, height: 24)
        static let sizingConcurrency = 4
        static let gitMaximumWait: TimeInterval = 5
        static let indexRebuildDelay: TimeInterval = 1.5
    }

    private enum Copy {
        static let goUp = "Subir a la carpeta superior"
        static let goHere = "Ir en la terminal a la carpeta seleccionada"
        static let goToFolder = "Ir a esta carpeta en la terminal"
        static let noFolder = "Sin carpeta"
        static let empty = "Carpeta vacía"
        static let unreadable = "No se puede leer esta carpeta"
        static let open = "Abrir"
        static let openInNewTab = "Abrir en otra pestaña"
        static let openDefault = "Abrir con la app predeterminada"
        static let reveal = "Mostrar en Finder"
        static let copyPath = "Copiar ruta"
        static let insertPath = "Insertar ruta en la terminal"
        static let showHidden = "Mostrar archivos ocultos"
        static let hideHidden = "Ocultar archivos ocultos"
        static let places = "Ubicaciones y discos"
        static let home = "Inicio"
        static let desktop = "Escritorio"
        static let documents = "Documentos"
        static let downloads = "Descargas"
        static let volumes = "Discos"
        static let rootDisk = "Disco del sistema ( / )"
        static let folder = "Carpeta"
        static let folderChanges = "•"
        static let measuring = "…"
        static let search = "Buscar archivos"
        static let searching = "Buscando…"
        static let noResults = "Sin resultados"
        static let newFile = "Nuevo archivo…"
        static let newFolder = "Nueva carpeta…"
        static let rename = "Renombrar…"
        static let trash = "Mover a la papelera"
        static let accept = "Aceptar"
        static let cancel = "Cancelar"
        static let noResultsPartial = "Sin resultados en los primeros elementos indexados"

        static func gitLetter(_ change: GitChange) -> String {
            switch change {
            case .untracked: "U"
            case .added: "A"
            case .renamed: "R"
            case .modified: "M"
            case .deleted: "D"
            case .conflicted: "!"
            }
        }

        static func gitDescription(_ change: GitChange, isDirectory: Bool) -> String {
            if isDirectory { return "Git: contiene cambios" }
            switch change {
            case .untracked: return "Git: nuevo, sin seguimiento"
            case .added: return "Git: añadido"
            case .renamed: return "Git: renombrado"
            case .modified: return "Git: modificado"
            case .deleted: return "Git: eliminado"
            case .conflicted: return "Git: en conflicto"
            }
        }
    }

    private static let cellIdentifier = NSUserInterfaceItemIdentifier("file")
    private static let rowIdentifier = NSUserInterfaceItemIdentifier("fileRow")
    private static let showsHiddenKey = "FilesShowHidden"

    private var palette: ThemePalette
    private let actions: SidebarActions
    private let outline = FilesOutlineView()
    private var expandedBeforeSearch: [String]?
    private let folderIcon = NSImageView()
    private let folderLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize, weight: .semibold))
    private let placeholder = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize))
    private var upButton = NSButton()
    private var goHereButton = NSButton()
    private var hiddenButton = NSButton()
    private var placesButton = NSButton()
    private let placesMenu = NSMenu()
    private let icons = FileIconCache(size: PanelStyle.iconSize)
    private let folderSizes = FolderSizeCache(
        workQueue: DispatchQueue(label: "terminal-h.folder-size", qos: .userInitiated, attributes: .concurrent),
        concurrency: Layout.sizingConcurrency)
    private let listingQueue = DispatchQueue(label: "terminal-h.sidebar.files", qos: .userInitiated)
    private let indexQueue = DispatchQueue(label: "terminal-h.sidebar.file-index", qos: .userInitiated)
    private let searchQueue = DispatchQueue(label: "terminal-h.sidebar.file-search", qos: .userInitiated)
    private var searchField = NSSearchField()
    private var searchModel: FileSearchModel?
    private var indexGeneration = 0
    private var isIndexing = false
    private var indexIsStale = false
    private var indexRebuildScheduled = false
    private var searchGeneration = 0
    private var searchResults: [FileNode]?
    private var searchTicket: SearchTicket?

    private final class SearchTicket: @unchecked Sendable {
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
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let enter: UInt16 = 76
    }

    private var root: FileNode?
    private var rootPath: String?
    private var terminalDirectory: String?
    private var followedPane: Int?
    private var needsRootLoad = false
    private var showsHidden = UserDefaults.standard.bool(forKey: FilesPanelController.showsHiddenKey)
    private var isActive = false
    private var generation = 0
    private var watcher: FileSystemWatcher?
    private var resumeEventID: FSEventStreamEventId?
    private let gitQueue = DispatchQueue(label: "terminal-h.sidebar.git", qos: .utility)
    private var gitStatus: GitStatusSnapshot?
    private var gitWatcher: FileSystemWatcher?
    private var gitRefresh: DispatchWorkItem?
    private var gitRefreshWaitingSince: Date?

    init(palette: ThemePalette, actions: SidebarActions) {
        self.palette = palette
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
        folderSizes.setPaused(true)
        folderSizes.onMeasured = { [weak self] paths in self?.redrawSizes(of: paths) }
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView()
        upButton = PanelStyle.iconButton(symbol: "arrow.up", toolTip: Copy.goUp, target: self, action: #selector(goUp))
        goHereButton = PanelStyle.iconButton(
            symbol: "terminal", toolTip: Copy.goHere, target: self, action: #selector(goHere))
        hiddenButton = PanelStyle.iconButton(
            symbol: "eye", toolTip: Copy.showHidden, target: self, action: #selector(toggleHidden))
        placesButton = PanelStyle.iconButton(
            symbol: "externaldrive", toolTip: Copy.places, target: self, action: #selector(showPlaces))
        placesMenu.delegate = self
        folderIcon.image = PanelStyle.symbol(
            "folder.fill", description: Copy.folder, pointSize: Layout.folderSymbolSize)
        folderLabel.lineBreakMode = .byTruncatingMiddle
        let header = NSStackView(views: [folderIcon, folderLabel, placesButton, hiddenButton, upButton, goHereButton])
        header.orientation = .horizontal
        header.spacing = Layout.spacing
        header.distribution = .fill
        folderLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for fixed in [folderIcon, placesButton, hiddenButton, upButton, goHereButton] {
            fixed.setContentHuggingPriority(.required, for: .horizontal)
            fixed.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        header.translatesAutoresizingMaskIntoConstraints = false
        configureOutline()
        searchField = PanelStyle.searchField(placeholder: Copy.search, target: self, action: #selector(searchChanged))
        searchField.delegate = self
        let scroll = PanelStyle.scrollView(for: outline)
        placeholder.alignment = .center
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        [header, searchField, scroll, placeholder].forEach(root.addSubview)
        let inset = PanelStyle.inset
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.heightAnchor.constraint(equalToConstant: Layout.headerHeight),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset + 4),
            upButton.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            goHereButton.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            hiddenButton.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            placesButton.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            searchField.topAnchor.constraint(equalTo: header.bottomAnchor),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: Layout.spacing),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            placeholder.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            placeholder.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: Layout.headerHeight),
            placeholder.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, constant: -2 * inset),
        ])
        view = root
        apply(palette: palette)
        renderHeader()
        renderPlaceholder()
    }

    private func configureOutline() {
        PanelStyle.configure(outline)
        let column = NSTableColumn(identifier: Self.cellIdentifier)
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.rowHeight = Layout.rowHeight
        outline.indentationPerLevel = Layout.indentation
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(doubleClicked)
        outline.onCommandClick = { [weak self] row in
            guard let node = self?.outline.item(atRow: row) as? FileNode, !node.isExpandable else { return false }
            self?.openInNewTab(node)
            return true
        }
        outline.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.setDraggingSourceOperationMask(.copy, forLocal: true)
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
    }

    func update(_ context: SidebarContext) {
        let paneChanged = context.paneID != followedPane
        guard paneChanged || context.workingDirectory != terminalDirectory else { return }
        followedPane = context.paneID
        terminalDirectory = context.workingDirectory
        if let document = context.documentPath, let rootPath, Self.path(document, isInside: rootPath) {
            reveal(document)
            return
        }
        guard Self.standardized(context.workingDirectory) != rootPath || root == nil && !needsRootLoad else { return }
        setRoot(context.workingDirectory)
    }

    static func standardized(_ path: String?) -> String? {
        path.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.path }
    }

    static func path(_ path: String, isInside folder: String) -> Bool {
        let file = URL(fileURLWithPath: path).standardizedFileURL.path
        return file.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    private func reveal(_ path: String) {
        guard isViewLoaded, let root else { return }
        let resolved = FileListing.resolvedPath(of: URL(fileURLWithPath: path))
        guard let node = root.node(atResolvedPath: resolved) else { return }
        let row = outline.row(forItem: node)
        guard row >= 0 else { return }
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outline.scrollRowToVisible(row)
    }

    func apply(palette: ThemePalette) {
        self.palette = palette
        guard isViewLoaded else { return }
        folderIcon.contentTintColor = NSColor(panel: palette.accent)
        folderLabel.textColor = NSColor(panel: palette.foreground)
        placeholder.textColor = NSColor(panel: palette.muted)
        upButton.contentTintColor = NSColor(panel: palette.muted)
        goHereButton.contentTintColor = NSColor(panel: palette.muted)
        placesButton.contentTintColor = NSColor(panel: palette.muted)
        renderHiddenButton()
        PanelStyle.recolorVisibleRows(of: outline, palette: palette)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        folderSizes.setPaused(!active)
        if active {
            if needsRootLoad {
                loadRoot()
            } else {
                if resumeEventID == nil { folderSizes.invalidateAll() }
                startWatching()
                relist(root?.loadedDirectories() ?? [])
                scheduleGitRefresh(after: 0)
            }
        } else {
            stopWatching()
        }
    }

    private func setRoot(_ path: String?) {
        stopWatching()
        generation += 1
        resumeEventID = nil
        gitStatus = nil
        rootPath = Self.standardized(path)
        folderSizes.focus(on: rootPath.map { FileListing.resolvedPath(of: URL(fileURLWithPath: $0)) })
        root = nil
        needsRootLoad = true
        if isViewLoaded { searchField.stringValue = "" }
        searchGeneration += 1
        resetSearchIndex()
        searchResults = nil
        expandedBeforeSearch = nil
        if isViewLoaded {
            outline.reloadData()
            renderHeader()
            renderPlaceholder()
        }
        if isActive { loadRoot() }
    }

    private func loadRoot() {
        needsRootLoad = false
        guard let rootPath else { return }
        let url = URL(fileURLWithPath: rootPath, isDirectory: true)
        let showsHidden = showsHidden
        let token = generation
        listingQueue.async { [weak self] in
            let node = FileNode(root: FileListing.entry(for: url))
            let entries = FileListing.entries(in: url, showsHidden: showsHidden)
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                node.merge(entries)
                self.root = node
                self.outline.reloadData()
                self.renderPlaceholder()
                if self.isActive {
                    self.startWatching()
                    self.scheduleGitRefresh(after: 0)
                }
            }
        }
    }

    private func refresh(_ change: FileSystemWatcher.Change) {
        guard let root, root.children != nil else { return }
        markSearchIndexStale(after: change, under: root.resolvedPath)
        scheduleGitRefresh(after: Layout.gitDelay)
        switch change {
        case .everything:
            folderSizes.invalidateAll()
            redrawSizes(of: nil)
            relist(root.loadedDirectories())
        case .directories(let paths):
            let dropped = paths.reduce(into: Set<String>()) { $0.formUnion(folderSizes.invalidate(under: $1)) }
            redrawSizes(of: dropped)
            relist(root.loadedDirectories().filter { paths.contains($0.resolvedPath) })
        }
    }

    private func relist(_ targets: [FileNode]) {
        guard !targets.isEmpty else { return }
        let urls = targets.map(\.url)
        let showsHidden = showsHidden
        let token = generation
        listingQueue.async { [weak self] in
            let listings = urls.map { FileListing.entries(in: $0, showsHidden: showsHidden) }
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                self.apply(listings: listings, to: targets)
            }
        }
    }

    private func apply(listings: [[FileEntry]?], to targets: [FileNode]) {
        let selected = outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? FileNode }
        for (node, entries) in zip(targets, listings) {
            node.merge(entries)
        }
        if targets.contains(where: { $0 === root }) {
            outline.reloadData()
        } else {
            targets.forEach { outline.reloadItem($0, reloadChildren: true) }
        }
        let rows = IndexSet(selected.map { outline.row(forItem: $0) }.filter { $0 >= 0 })
        outline.selectRowIndexes(rows, byExtendingSelection: false)
        renderPlaceholder()
    }

    private func list(_ node: FileNode) {
        node.isLoading = true
        let url = node.url
        let showsHidden = showsHidden
        let token = generation
        listingQueue.async { [weak self] in
            let entries = FileListing.entries(in: url, showsHidden: showsHidden)
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                node.merge(entries)
                self.outline.reloadItem(node, reloadChildren: true)
            }
        }
    }

    private func startWatching() {
        guard watcher == nil, isActive, let root else { return }
        watcher = FileSystemWatcher(path: root.resolvedPath, since: resumeEventID) { [weak self] change in
            MainActor.assumeIsolated { self?.refresh(change) }
        }
        resumeEventID = nil
    }

    private func stopWatching() {
        if let watcher { resumeEventID = watcher.lastEventID }
        watcher?.stop()
        watcher = nil
        gitWatcher?.stop()
        gitWatcher = nil
        gitRefresh?.cancel()
        gitRefresh = nil
        gitRefreshWaitingSince = nil
    }

    private func scheduleGitRefresh(after delay: TimeInterval) {
        gitRefresh?.cancel()
        guard isActive, let rootPath else {
            gitRefreshWaitingSince = nil
            return
        }
        let waitingSince = gitRefreshWaitingSince ?? Date()
        gitRefreshWaitingSince = waitingSince
        let remaining = max(0, Layout.gitMaximumWait - Date().timeIntervalSince(waitingSince))
        let token = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.gitRefreshWaitingSince = nil
            self.gitQueue.async { [weak self] in
                let reading = GitStatusProbe.read(rootPath)
                DispatchQueue.main.async {
                    guard let self, token == self.generation, self.isActive else { return }
                    switch reading {
                    case .snapshot(let snapshot): self.apply(gitStatus: snapshot)
                    case .notARepository: self.apply(gitStatus: nil)
                    case .unavailable: break
                    }
                }
            }
        }
        gitRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + min(delay, remaining), execute: work)
    }

    private func apply(gitStatus snapshot: GitStatusSnapshot?) {
        watchGitDirectory(of: snapshot?.repository)
        guard snapshot != gitStatus else { return }
        gitStatus = snapshot
        guard isViewLoaded else { return }
        let visible = outline.rows(in: outline.visibleRect)
        for row in visible.lowerBound..<visible.upperBound {
            guard let node = outline.item(atRow: row) as? FileNode,
                let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? IconTextCellView
            else { continue }
            renderGit(node, in: cell)
            cell.apply(palette: palette)
        }
    }

    private func watchGitDirectory(of repository: GitRepository?) {
        guard let repository, let rootPath, !repository.gitDirectory.hasPrefix(rootPath + "/") else {
            gitWatcher?.stop()
            gitWatcher = nil
            return
        }
        guard gitWatcher == nil else { return }
        gitWatcher = FileSystemWatcher(path: repository.gitDirectory) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleGitRefresh(after: Layout.gitDelay) }
        }
    }

    private func gitChange(of node: FileNode) -> GitChange? {
        gitStatus?.change(at: node.url.path, isDirectory: node.isExpandable)
    }

    private func renderGit(_ node: FileNode, in cell: IconTextCellView) {
        let change = gitChange(of: node)
        cell.emphasis = change.map(gitColor)
        cell.badge.stringValue = change.map { node.isExpandable ? Copy.folderChanges : Copy.gitLetter($0) } ?? ""
        cell.toolTip = [node.url.path, change.map { Copy.gitDescription($0, isDirectory: node.isExpandable) }]
            .compactMap { $0 }.joined(separator: "\n")
    }

    private func gitColor(_ change: GitChange) -> HexColor {
        switch change {
        case .untracked, .added, .renamed: palette.success
        case .modified: palette.warning
        case .deleted, .conflicted: palette.danger
        }
    }

    private func sizeText(for node: FileNode) -> String {
        guard node.isExpandable || node.entry.isPackage else {
            return node.entry.size.map { FolderSizing.format($0) } ?? ""
        }
        if folderSizes.size(of: node.resolvedPath) == nil { folderSizes.request(node.resolvedPath) }
        guard let size = folderSizes.displaySize(of: node.resolvedPath) else {
            return folderSizes.isAwaited(node.resolvedPath) ? Copy.measuring : ""
        }
        return FolderSizing.format(size.bytes, isPartial: size.isPartial)
    }

    private func redrawSizes(of paths: Set<String>?) {
        guard isViewLoaded, paths?.isEmpty != true else { return }
        let visible = outline.rows(in: outline.visibleRect)
        for row in visible.lowerBound..<visible.upperBound {
            guard let node = outline.item(atRow: row) as? FileNode, node.searchHint == nil,
                node.isExpandable || node.entry.isPackage,
                paths?.contains(node.resolvedPath) ?? true,
                let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? IconTextCellView
            else { continue }
            cell.trailing.stringValue = sizeText(for: node)
        }
    }

    private func renderHeader() {
        let name = rootPath.map { $0 == "/" ? "/" : ($0 as NSString).lastPathComponent }
        folderLabel.stringValue = name ?? Copy.noFolder
        folderLabel.toolTip = rootPath.map { ($0 as NSString).abbreviatingWithTildeInPath }
        upButton.isEnabled = rootPath.map { $0 != "/" } ?? false
        goHereButton.isEnabled = rootPath != nil
    }

    private func renderPlaceholder() {
        let message: String? =
            if let searchResults {
                searchResults.isEmpty ? emptySearchMessage : nil
            } else if isSearching {
                Copy.searching
            } else if rootPath == nil {
                Copy.noFolder
            } else if let root, root.isUnreadable {
                Copy.unreadable
            } else if let root, root.children?.isEmpty == true {
                Copy.empty
            } else {
                nil
            }
        placeholder.stringValue = message ?? ""
        placeholder.isHidden = message == nil
    }

    @objc private func goUp() {
        guard let rootPath, rootPath != "/" else { return }
        setRoot((rootPath as NSString).deletingLastPathComponent)
    }

    @objc private func goHere() {
        let selected = outline.selectedRow >= 0 ? outline.item(atRow: outline.selectedRow) as? FileNode : nil
        if let selected {
            changeTerminalDirectory(to: Self.directory(of: selected))
        } else if let rootPath {
            changeTerminalDirectory(to: rootPath)
        }
    }

    private func changeTerminalDirectory(to path: String) {
        if !actions.changeDirectory(path) { NSSound.beep() }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        let node = outline.selectedRow >= 0 ? outline.item(atRow: outline.selectedRow) as? FileNode : nil
        switch (event.keyCode, flags) {
        case (KeyCode.returnKey, []), (KeyCode.enter, []):
            guard let node else { return false }
            open(node)
        case (KeyCode.returnKey, .command), (KeyCode.enter, .command):
            guard let node else { return false }
            openInNewTab(node)
        case (KeyCode.space, []):
            guard let node else { return false }
            if node.isExpandable, searchResults == nil {
                if outline.isItemExpanded(node) { outline.collapseItem(node) } else { outline.expandItem(node) }
            } else {
                open(node)
            }
        case (KeyCode.escape, []):
            guard isSearching else { return false }
            searchField.stringValue = ""
            searchChanged()
        case (KeyCode.delete, .command):
            guard let node, node.searchHint == nil else { return false }
            moveToTrash(node)
        default:
            return false
        }
        return true
    }

    private static func directory(of node: FileNode) -> String {
        node.isExpandable ? node.url.path : node.url.deletingLastPathComponent().path
    }

    @objc private func doubleClicked() {
        guard let node = outline.item(atRow: outline.clickedRow) as? FileNode else { return }
        open(node)
    }

    private func open(_ node: FileNode) {
        if node.isExpandable {
            if !actions.changeDirectory(node.url.path) { setRoot(node.url.path) }
        } else if node.entry.isPackage {
            NSWorkspace.shared.open(node.url)
        } else {
            actions.openFile(node.url, false)
        }
    }

    private func openInNewTab(_ node: FileNode) {
        guard !node.isExpandable, !node.entry.isPackage else { return open(node) }
        actions.openFile(node.url, true)
    }

    @objc private func openInNewTabClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        openInNewTab(node)
    }

    private func clickedNode() -> FileNode? {
        outline.clickedRow >= 0 ? outline.item(atRow: outline.clickedRow) as? FileNode : nil
    }

    @objc private func openClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        open(node)
    }

    @objc private func openWithDefaultApp(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        NSWorkspace.shared.open(node.url)
    }

    @objc private func revealInFinder(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        NSWorkspace.shared.activateFileViewerSelecting([node.url])
    }

    @objc private func copyPath(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(node.url.path, forType: .string)
    }

    @objc private func insertPath(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        actions.insertText(ShellQuoting.escape(node.url.path))
    }

    @objc private func goToFolder(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        changeTerminalDirectory(to: Self.directory(of: node))
    }

    private func targetDirectory(for node: FileNode?) -> URL? {
        if let node { return URL(fileURLWithPath: Self.directory(of: node), isDirectory: true) }
        return rootPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func askForName(title: String, initial: String, then action: @escaping (String) -> Void) {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(frame: NSRect(origin: .zero, size: Layout.nameFieldSize))
        field.stringValue = initial
        alert.accessoryView = field
        alert.addButton(withTitle: Copy.accept)
        alert.addButton(withTitle: Copy.cancel)
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !name.isEmpty, !name.contains("/"), name != initial else {
                return
            }
            action(name)
        }
    }

    private func report(_ error: Error) {
        guard let window = view.window else { return }
        let alert = NSAlert(error: error)
        alert.beginSheetModal(for: window)
    }

    private func refreshAfterFileOperation() {
        relist(root?.loadedDirectories() ?? [])
    }

    @objc private func newFile(_ sender: NSMenuItem) {
        guard let directory = targetDirectory(for: sender.representedObject as? FileNode) else { return }
        askForName(title: Copy.newFile, initial: "") { [weak self] name in
            let url = directory.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: url.path) else {
                NSSound.beep()
                return
            }
            do {
                try Data().write(to: url, options: .withoutOverwriting)
                self?.refreshAfterFileOperation()
                self?.actions.openFile(url, false)
            } catch {
                self?.report(error)
            }
        }
    }

    @objc private func newFolder(_ sender: NSMenuItem) {
        guard let directory = targetDirectory(for: sender.representedObject as? FileNode) else { return }
        askForName(title: Copy.newFolder, initial: "") { [weak self] name in
            do {
                try FileManager.default.createDirectory(
                    at: directory.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: false)
                self?.refreshAfterFileOperation()
            } catch {
                self?.report(error)
            }
        }
    }

    @objc private func rename(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        askForName(title: Copy.rename, initial: node.name) { [weak self] name in
            let target = node.url.deletingLastPathComponent().appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: target.path) else {
                NSSound.beep()
                return
            }
            do {
                try FileManager.default.moveItem(at: node.url, to: target)
                self?.refreshAfterFileOperation()
            } catch {
                self?.report(error)
            }
        }
    }

    @objc private func trashClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FileNode else { return }
        moveToTrash(node)
    }

    private func moveToTrash(_ node: FileNode) {
        do {
            try FileManager.default.trashItem(at: node.url, resultingItemURL: nil)
            refreshAfterFileOperation()
        } catch {
            report(error)
        }
    }

    @objc private func toggleHidden() {
        showsHidden.toggle()
        UserDefaults.standard.set(showsHidden, forKey: Self.showsHiddenKey)
        renderHiddenButton()
        relist(root?.loadedDirectories() ?? [])
        resetSearchIndex()
        if isSearching { searchChanged() }
    }

    private func renderHiddenButton() {
        let title = showsHidden ? Copy.hideHidden : Copy.showHidden
        hiddenButton.image = PanelStyle.symbol(showsHidden ? "eye.fill" : "eye.slash", description: title)
        hiddenButton.toolTip = title
        hiddenButton.setAccessibilityLabel(title)
        hiddenButton.contentTintColor = NSColor(panel: showsHidden ? palette.accent : palette.muted)
    }

    @objc private func showPlaces() {
        placesMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: placesButton.bounds.height + 2), in: placesButton)
    }

    private func fillPlaces(_ menu: NSMenu) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders: [(String, String, URL)] = [
            (Copy.home, "house", home),
            (Copy.desktop, "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
            (Copy.documents, "doc", home.appendingPathComponent("Documents")),
            (Copy.downloads, "arrow.down.circle", home.appendingPathComponent("Downloads")),
        ]
        for (title, symbol, url) in folders { menu.addItem(placeItem(title, symbol: symbol, path: url.path)) }
        menu.addItem(.separator())
        let header = NSMenuItem(title: Copy.volumes, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(placeItem(Copy.rootDisk, symbol: "internaldrive", path: "/"))
        for volume in Self.mountedVolumes() {
            menu.addItem(
                placeItem(
                    volume.name, symbol: volume.isRemovable ? "externaldrive" : "internaldrive", path: volume.path))
        }
    }

    private func placeItem(_ title: String, symbol: String, path: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(openPlace(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = path
        item.image = PanelStyle.symbol(symbol, description: title)
        item.toolTip = path
        item.state = path == rootPath ? .on : .off
        return item
    }

    @objc private func openPlace(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        setRoot(path)
    }

    struct Volume: Equatable {
        let name: String
        let path: String
        let isRemovable: Bool
    }

    static func mountedVolumes() -> [Volume] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey]
        let urls =
            FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes])
            ?? []
        return urls.filter { $0.path.hasPrefix("/Volumes/") }.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Volume(
                name: values?.volumeLocalizedName ?? url.lastPathComponent, path: url.path,
                isRemovable: (values?.volumeIsRemovable ?? false) || (values?.volumeIsEjectable ?? false))
        }
    }
}

extension FilesPanelController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let searchResults { return item == nil ? searchResults.count : 0 }
        guard let node = (item as? FileNode) ?? root else { return 0 }
        if node.needsListing { list(node) }
        return node.children?.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let searchResults, item == nil, searchResults.indices.contains(index) { return searchResults[index] }
        guard let node = (item as? FileNode) ?? root, let children = node.children, children.indices.contains(index)
        else {
            return FileNode(
                FileEntry(name: "", url: URL(fileURLWithPath: "/"), isDirectory: false, isPackage: false),
                resolvedPath: "/")
        }
        return children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        searchResults == nil && (item as? FileNode)?.isExpandable ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        (item as? FileNode).map { $0.url as NSURL }
    }
}

final class FilesOutlineView: NSOutlineView {
    var onKey: ((NSEvent) -> Bool)?
    var onCommandClick: ((Int) -> Bool)?

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.command), row >= 0 {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if event.clickCount > 1 || onCommandClick?(row) == true { return }
        }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

extension FilesPanelController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any)
        -> String?
    {
        (item as? FileNode)?.name
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? FileNode else { return nil }
        let cell =
            outlineView.makeView(withIdentifier: Self.cellIdentifier, owner: nil) as? IconTextCellView
            ?? IconTextCellView(identifier: Self.cellIdentifier, iconSize: PanelStyle.iconSize, showsSubtitle: false)
        cell.title.stringValue = node.name
        cell.title.lineBreakMode = .byTruncatingMiddle
        cell.icon.image = icons.icon(for: node.entry)
        cell.isDimmed = node.name.hasPrefix(".")
        cell.trailing.stringValue = node.searchHint ?? sizeText(for: node)
        renderGit(node, in: cell)
        cell.apply(palette: palette)
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row =
            outlineView.makeView(withIdentifier: Self.rowIdentifier, owner: nil) as? PanelRowView ?? PanelRowView()
        row.identifier = Self.rowIdentifier
        row.palette = palette
        return row
    }
}

extension FilesPanelController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu === placesMenu {
            fillPlaces(menu)
            return
        }
        if let node = clickedNode() {
            var items: [(String, Selector)] = [(Copy.open, #selector(openClicked(_:)))]
            if !node.isExpandable, !node.entry.isPackage {
                items.append((Copy.openInNewTab, #selector(openInNewTabClicked(_:))))
            }
            items += [
                (Copy.openDefault, #selector(openWithDefaultApp(_:))),
                (Copy.reveal, #selector(revealInFinder(_:))),
                (Copy.copyPath, #selector(copyPath(_:))),
                (Copy.insertPath, #selector(insertPath(_:))),
                (Copy.goToFolder, #selector(goToFolder(_:))),
            ]
            for (title, action) in items {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = node
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        let node = clickedNode()
        var fileItems: [(String, Selector)] = [
            (Copy.newFile, #selector(newFile(_:))), (Copy.newFolder, #selector(newFolder(_:))),
        ]
        if node != nil, searchResults == nil {
            fileItems += [(Copy.rename, #selector(rename(_:))), (Copy.trash, #selector(trashClicked(_:)))]
        }
        if rootPath != nil {
            for (title, action) in fileItems {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = node
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        let hidden = NSMenuItem(title: Copy.showHidden, action: #selector(toggleHidden), keyEquivalent: "")
        hidden.target = self
        hidden.state = showsHidden ? .on : .off
        menu.addItem(hidden)
    }
}

extension FilesPanelController: NSSearchFieldDelegate {
    private var searchQuery: String {
        searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { isViewLoaded && !searchQuery.isEmpty }

    var outlineForTesting: NSOutlineView? { isViewLoaded ? outline : nil }

    var rootPathForTesting: String? { rootPath }

    func goUpForTesting() { goUp() }

    func searchForTesting(_ query: String) {
        searchField.stringValue = query
        searchChanged()
    }

    func focusSearch() {
        _ = view
        view.window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    private var emptySearchMessage: String {
        if isIndexing && searchModel == nil { return Copy.searching }
        return searchModel?.isComplete == false ? Copy.noResultsPartial : Copy.noResults
    }

    @objc private func searchChanged() {
        searchGeneration += 1
        let query = searchQuery
        guard !query.isEmpty else {
            searchTicket?.cancel()
            searchResults = nil
            outline.reloadData()
            restoreExpansionAfterSearch()
            renderPlaceholder()
            return
        }
        if let searchModel {
            runSearch(query, in: searchModel)
            if indexIsStale { scheduleIndexRebuild() }
        } else {
            buildSearchIndex()
        }
        renderPlaceholder()
    }

    private func resetSearchIndex() {
        indexGeneration += 1
        searchModel = nil
        isIndexing = false
        indexIsStale = false
    }

    private func markSearchIndexStale(after change: FileSystemWatcher.Change, under rootPath: String) {
        guard searchModel != nil || isIndexing else { return }
        if case .directories(let paths) = change,
            paths.allSatisfy({ FileSearchIndex.isSkipped($0, under: rootPath) })
        {
            return
        }
        indexIsStale = true
        scheduleIndexRebuild()
    }

    private func scheduleIndexRebuild() {
        guard isSearching, !indexRebuildScheduled else { return }
        indexRebuildScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.indexRebuildDelay) { [weak self] in
            guard let self else { return }
            self.indexRebuildScheduled = false
            guard self.indexIsStale, self.isSearching else { return }
            if self.isIndexing { self.scheduleIndexRebuild() } else { self.buildSearchIndex() }
        }
    }

    private func buildSearchIndex() {
        guard !isIndexing, let rootPath else { return }
        isIndexing = true
        indexIsStale = false
        let url = URL(fileURLWithPath: rootPath, isDirectory: true)
        let showsHidden = showsHidden
        let token = indexGeneration
        indexQueue.async { [weak self] in
            let model = FileSearchModel(FileSearchIndex.scan(url, showsHidden: showsHidden))
            DispatchQueue.main.async {
                guard let self, token == self.indexGeneration else { return }
                self.isIndexing = false
                self.searchModel = model
                if self.isSearching { self.runSearch(self.searchQuery, in: model) }
                if self.indexIsStale { self.scheduleIndexRebuild() }
            }
        }
    }

    private func runSearch(_ query: String, in model: FileSearchModel) {
        guard let rootPath else { return }
        let token = searchGeneration
        let base = URL(fileURLWithPath: rootPath, isDirectory: true)
        searchTicket?.cancel()
        let ticket = SearchTicket()
        searchTicket = ticket
        searchQueue.async { [weak self] in
            let files = model.results(for: query, isCancelled: { ticket.isCancelled })
            guard !ticket.isCancelled else { return }
            DispatchQueue.main.async {
                guard let self, token == self.searchGeneration else { return }
                self.show(searchResults: files, under: base)
            }
        }
    }

    private func restoreExpansionAfterSearch() {
        guard let paths = expandedBeforeSearch else { return }
        expandedBeforeSearch = nil
        for path in paths.sorted(by: { $0.count < $1.count }) {
            if let node = root?.node(atResolvedPath: path) { outline.expandItem(node) }
        }
    }

    private func rememberExpansionBeforeSearch() {
        guard expandedBeforeSearch == nil, searchResults == nil else { return }
        expandedBeforeSearch = (0..<outline.numberOfRows).compactMap { row in
            guard let node = outline.item(atRow: row) as? FileNode, outline.isItemExpanded(node) else { return nil }
            return node.resolvedPath
        }
    }

    private func show(searchResults files: [IndexedFile], under base: URL) {
        rememberExpansionBeforeSearch()
        searchResults = files.map { file in
            let url = base.appendingPathComponent(file.relativePath, isDirectory: file.isDirectory)
            let isPackage = file.isDirectory && NSWorkspace.shared.isFilePackage(atPath: url.path)
            let node = FileNode(
                FileEntry(name: file.name, url: url, isDirectory: file.isDirectory, isPackage: isPackage),
                resolvedPath: url.path)
            node.searchHint = FileSearchModel.folderHint(for: file)
            return node
        }
        outline.reloadData()
        if !files.isEmpty { outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        renderPlaceholder()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === searchField, let searchResults, !searchResults.isEmpty else { return false }
        let selected = max(outline.selectedRow, 0)
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            guard let node = outline.item(atRow: selected) as? FileNode else { return false }
            open(node)
            return true
        case #selector(NSResponder.moveDown(_:)):
            outline.selectRowIndexes(
                IndexSet(integer: min(selected + 1, searchResults.count - 1)), byExtendingSelection: false)
            outline.scrollRowToVisible(outline.selectedRow)
            return true
        case #selector(NSResponder.moveUp(_:)):
            outline.selectRowIndexes(IndexSet(integer: max(selected - 1, 0)), byExtendingSelection: false)
            outline.scrollRowToVisible(outline.selectedRow)
            return true
        default:
            return false
        }
    }
}
