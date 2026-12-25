import AppKit
import InterfaceKit
import SystemProbe
import TerminalCore

final class FilesPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static var rowHeight: CGFloat { PanelStyle.scaled(27) }
        static var indentation: CGFloat { PanelStyle.scaled(12) }
        static var headerHeight: CGFloat { PanelStyle.scaled(40) }
        static let spacing: CGFloat = 8
    }

    private static let sizingConcurrency = 4
    private static let showsHiddenKey = "FilesShowHidden"

    let actions: SidebarActions
    let outline = FilesOutlineView()
    let icons = FileIconCache(size: PanelStyle.iconSize)
    let folderSizes = FolderSizeCache(
        workQueue: DispatchQueue(label: "terminal-h.folder-size", qos: .userInitiated, attributes: .concurrent),
        concurrency: sizingConcurrency)
    let git = GitStatusMonitor()
    let search = FileSearchSession()
    lazy var preview = FilePreview(
        file: { [weak self] in self?.selectedNode?.url },
        sourceFrame: { [weak self] in self?.selectedRowFrame ?? .zero },
        onKey: { [weak self] event in self?.outline.keyDown(with: event) })
    lazy var operations = FileOperations(
        window: { [weak self] in self?.view.window }, onFinish: { [weak self] in self?.relistLoadedFolders() })
    private(set) var palette: ThemePalette
    private(set) var searchField = NSSearchField()
    var searchResults: [FileNode]?
    var expandedBeforeSearch: [String]?
    private(set) var root: FileNode?
    private(set) var rootPath: String?
    private(set) var showsHidden = UserDefaults.standard.bool(forKey: showsHiddenKey)

    private lazy var header = FilesHeaderView(
        target: self, places: #selector(showPlaces), hidden: #selector(toggleHidden), up: #selector(goUp),
        goHere: #selector(goHere))
    private let placeholder = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize))
    private let listingQueue = DispatchQueue(label: "terminal-h.sidebar.files", qos: .userInitiated)
    private var terminalDirectory: String?
    private var followedPane: Int?
    private var needsRootLoad = false
    private var isActive = false
    private var generation = 0
    private var watcher: FileSystemWatcher?
    private var resumeEventID: FSEventStreamEventId?

    init(palette: ThemePalette, actions: SidebarActions) {
        self.palette = palette
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
        folderSizes.setPaused(true)
        folderSizes.onMeasured = { [weak self] paths in self?.redrawSizes(of: paths) }
        git.onChange = { [weak self] in self?.redrawGitStatus() }
        search.onResults = { [weak self] files in self?.show(results: files) }
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView()
        configureOutline()
        searchField = PanelStyle.searchField(
            placeholder: FilesPanelCopy.search, target: self, action: #selector(searchChanged))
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
        header.show(hiddenFiles: showsHidden)
        header.show(path: rootPath)
        apply(palette: palette)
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
            guard let node = self?.node(atRow: row), !node.isExpandable else { return false }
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

    override func viewWillDisappear() {
        super.viewWillDisappear()
        preview.close()
    }

    func apply(palette: ThemePalette) {
        self.palette = palette
        guard isViewLoaded else { return }
        header.apply(palette: palette)
        placeholder.textColor = NSColor(palette.muted)
        PanelStyle.recolorVisibleRows(of: outline, palette: palette)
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

    private static func standardized(_ path: String?) -> String? {
        path.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.path }
    }

    private static func path(_ path: String, isInside folder: String) -> Bool {
        let file = URL(fileURLWithPath: path).standardizedFileURL.path
        return file.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    private func reveal(_ path: String) {
        guard isViewLoaded, let root else { return }
        let resolved = FileListing.resolvedPath(of: URL(fileURLWithPath: path))
        guard let node = root.node(atResolvedPath: resolved) else { return }
        let row = outline.row(forItem: node)
        if row >= 0 { outline.select(row: row) }
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        folderSizes.setPaused(!active)
        guard active else { return stopWatching() }
        guard !needsRootLoad else { return loadRoot() }
        if resumeEventID == nil { folderSizes.invalidateAll() }
        startWatching()
        relistLoadedFolders()
    }

    func setRoot(_ path: String?) {
        stopWatching()
        generation += 1
        resumeEventID = nil
        rootPath = Self.standardized(path)
        git.follow(rootPath)
        folderSizes.focus(on: rootPath.map { FileListing.resolvedPath(of: URL(fileURLWithPath: $0)) })
        root = nil
        needsRootLoad = true
        search.search("")
        resetSearchScope()
        searchResults = nil
        expandedBeforeSearch = nil
        if isViewLoaded {
            searchField.stringValue = ""
            outline.reloadData()
            header.show(path: rootPath)
            renderPlaceholder()
        }
        if isActive { loadRoot() }
    }

    private func resetSearchScope() {
        search.reset(to: rootPath.map { FileSearchSession.Scope(root: $0, showsHidden: showsHidden) })
    }

    private func loadRoot() {
        needsRootLoad = false
        guard let rootPath else { return }
        let url = URL(fileURLWithPath: rootPath, isDirectory: true)
        inListingQueue({ showsHidden in
            let node = FileNode(root: FileListing.entry(for: url))
            node.merge(FileListing.entries(in: url, showsHidden: showsHidden))
            return node
        }) { [weak self] node in
            guard let self else { return }
            self.root = node
            self.outline.reloadData()
            self.renderPlaceholder()
            if self.isActive { self.startWatching() }
        }
    }

    func relistLoadedFolders() { relist(root?.loadedDirectories() ?? []) }

    private func relist(_ targets: [FileNode]) {
        guard !targets.isEmpty else { return }
        let urls = targets.map(\.url)
        inListingQueue({ showsHidden in urls.map { FileListing.entries(in: $0, showsHidden: showsHidden) } }) {
            [weak self] listings in self?.apply(listings: listings, to: targets)
        }
    }

    func list(_ node: FileNode) {
        node.isLoading = true
        let url = node.url
        inListingQueue({ showsHidden in FileListing.entries(in: url, showsHidden: showsHidden) }) {
            [weak self] entries in
            node.merge(entries)
            self?.outline.reloadItem(node, reloadChildren: true)
        }
    }

    private func inListingQueue<Listing>(
        _ read: @escaping (_ showsHidden: Bool) -> Listing, then apply: @escaping (Listing) -> Void
    ) {
        let showsHidden = showsHidden
        let token = generation
        listingQueue.async { [weak self] in
            let listing = read(showsHidden)
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                apply(listing)
            }
        }
    }

    private func apply(listings: [[FileEntry]?], to targets: [FileNode]) {
        let selected = outline.selectedRowIndexes.compactMap(node(atRow:))
        for (node, entries) in zip(targets, listings) { node.merge(entries) }
        if targets.contains(where: { $0 === root }) {
            outline.reloadData()
        } else {
            targets.forEach { outline.reloadItem($0, reloadChildren: true) }
        }
        let rows = IndexSet(selected.map { outline.row(forItem: $0) }.filter { $0 >= 0 })
        outline.selectRowIndexes(rows, byExtendingSelection: false)
        renderPlaceholder()
    }

    private func startWatching() {
        guard isActive, let root else { return }
        git.resume()
        guard watcher == nil else { return }
        watcher = FileSystemWatcher(path: root.resolvedPath, since: resumeEventID) { [weak self] change in
            MainActor.assumeIsolated { self?.filesDidChange(change) }
        }
        resumeEventID = nil
    }

    private func stopWatching() {
        if let watcher { resumeEventID = watcher.lastEventID }
        watcher?.stop()
        watcher = nil
        git.pause()
    }

    private func filesDidChange(_ change: FileSystemWatcher.Change) {
        guard let root, root.children != nil else { return }
        search.filesDidChange(change, under: root.resolvedPath)
        git.filesDidChange()
        switch change {
        case .everything:
            folderSizes.invalidateAll()
            redrawSizes(of: nil)
            relistLoadedFolders()
        case .directories(let paths):
            let dropped = paths.reduce(into: Set<String>()) { $0.formUnion(folderSizes.invalidate(under: $1)) }
            redrawSizes(of: dropped)
            relist(root.loadedDirectories().filter { paths.contains($0.resolvedPath) })
        }
    }

    func renderPlaceholder() {
        let message: String? =
            if let searchResults {
                searchResults.isEmpty ? emptySearchMessage : nil
            } else if search.isSearching {
                FilesPanelCopy.searching
            } else if rootPath == nil {
                FilesPanelCopy.noFolder
            } else if let root, root.isUnreadable {
                FilesPanelCopy.unreadable
            } else if let root, root.children?.isEmpty == true {
                FilesPanelCopy.empty
            } else {
                nil
            }
        placeholder.stringValue = message ?? ""
        placeholder.isHidden = message == nil
    }

    @objc func goUp() {
        guard let rootPath, rootPath != "/" else { return }
        setRoot((rootPath as NSString).deletingLastPathComponent)
    }

    @objc private func goHere() {
        if let selectedNode {
            changeTerminalDirectory(to: selectedNode)
        } else if let rootPath, !actions.changeDirectory(rootPath) {
            NSSound.beep()
        }
    }

    @objc private func showPlaces() {
        let button = header.placesButton
        FilePlacesMenu.make(current: rootPath) { [weak self] path in self?.setRoot(path) }
            .popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 2), in: button)
    }

    @objc func toggleHidden() {
        showsHidden.toggle()
        UserDefaults.standard.set(showsHidden, forKey: Self.showsHiddenKey)
        header.show(hiddenFiles: showsHidden)
        relistLoadedFolders()
        resetSearchScope()
        if search.isSearching { searchChanged() }
    }
}
