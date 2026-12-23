import AppKit
import TerminalCore
import TerminalEngine
import TerminalPanels
import TerminalViewers

public typealias DocumentZoom = ViewerZoomStep

public final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, WorkspacePaneDelegate {
    private static let initialSize = NSSize(width: 1100, height: 700)
    private static let minimumSize = NSSize(width: 420, height: 260)
    private static let trafficLightsInset: CGFloat = 80
    private static let compactInset: CGFloat = 12

    private let engine: TerminalEngine
    private let services: WorkspaceServices
    private let workspace = NSViewController()
    private let tabBar = TabBarView()
    private let tabHost = NSView()
    private let statusBar = StatusBarView()
    private var statusHeight: NSLayoutConstraint?
    private var tabBarHeight: NSLayoutConstraint?
    private var sidebarScaleWork: DispatchWorkItem?
    private static let sidebarScaleDelay: TimeInterval = 0.35
    private var statusBarEnabled = true
    private lazy var sidebar = makeSidebar()
    private var split: NSSplitViewController?
    private var tabs: [WorkspaceTab] = []
    private var selectedTab = 0
    private var focusObservation: NSKeyValueObservation?
    private var themeObserver: NSObjectProtocol?
    private var closeConfirmed = false
    private let branches = GitBranchMonitor()
    private var chromeRefreshScheduled = false
    private var lastCommandSeen: [ObjectIdentifier: Int] = [:]

    public var onClose: ((WorkspaceWindowController) -> Void)?
    public var onBecomeKey: ((WorkspaceWindowController) -> Void)?

    public var activeWorkingDirectory: String? { currentTab?.currentPane?.workingDirectory }

    public var runningProcesses: [String] { tabs.flatMap(\.panes).compactMap(\.runningProcessName) }

    public var unsavedDocuments: [String] { tabs.flatMap(\.panes).compactMap(\.unsavedDocumentName) }

    public init(engine: TerminalEngine, services: WorkspaceServices, workingDirectory: String?) {
        self.engine = engine
        self.services = services
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.tabbingMode = .disallowed
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = Self.minimumSize
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self
        installContent(in: window)
        branches.onChange = { [weak self] directory, old, new in
            self?.branchDidChange(in: directory, from: old, to: new)
        }
        applyTheme()
        applyConfig(services.config)
        addTab(workingDirectory: workingDirectory)
        observeFocus(in: window)
        themeObserver = NotificationCenter.default.addObserver(
            forName: AppTheme.didChange, object: nil, queue: .main
        ) { [weak self] _ in self?.applyTheme() }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        themeObserver.map(NotificationCenter.default.removeObserver)
    }

    var tabsForTesting: [WorkspaceTab] { tabs }

    var selectedTabForTesting: Int { selectedTab }

    private var currentTab: WorkspaceTab? { tabs.indices.contains(selectedTab) ? tabs[selectedTab] : nil }

    private var activePane: (any WorkspacePane)? { currentTab?.currentPane }

    private var activeTerminal: TerminalPane? { activePane as? TerminalPane }

    private var targetTerminal: TerminalPane? {
        activeTerminal ?? currentTab?.panes.lazy.compactMap { $0 as? TerminalPane }.first
    }

    public func canPerform(_ command: AppCommand) -> Bool {
        switch command {
        case .clearScreen, .copyBlockOutput, .copyBlockCommand, .showHistory:
            return activeTerminal != nil
        case .previousBlock, .nextBlock:
            return activeTerminal.map { !$0.isEditingMultilineCommand } ?? false
        case .saveFile:
            return activePane is FileViewerPane
        default:
            return true
        }
    }

    public func focusActivePane() { activePane?.focus() }

    public func newTab() { addTab(workingDirectory: NSHomeDirectory()) }

    public func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        showTab(index)
    }

    public func selectLastTab() { selectTab(at: tabs.count - 1) }

    public func cycleTab(forward: Bool) {
        guard tabs.count > 1 else { return }
        showTab((selectedTab + (forward ? 1 : tabs.count - 1)) % tabs.count)
    }

    public func split(_ direction: SplitDirection) {
        guard let tab = currentTab, let pane = tab.currentPane else { return }
        let newPane = makeTerminalPane(workingDirectory: pane.workingDirectory)
        tab.container.split(pane, direction: direction, adding: newPane)
        tab.activePane = newPane
        refreshChrome()
        DispatchQueue.main.async { newPane.focus() }
    }

    public func closeActivePane() {
        guard let pane = activePane else {
            window?.close()
            return
        }
        confirmClose(of: [pane], scope: .pane) { [weak self, weak pane] in
            guard let self, let pane, pane.superview != nil else { return }
            pane.terminate()
            self.remove(pane)
        }
    }

    public func closeCurrentTab() { closeTab(at: selectedTab) }

    public func duplicateCurrentTab() { duplicateTab(at: selectedTab) }

    private func duplicateTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let source = tabs[index]
        let copy = WorkspaceTab()
        copy.container.copyLayout(of: source.container) { [unowned self] pane in
            let duplicate = self.duplicate(pane)
            if pane === source.currentPane { copy.activePane = duplicate }
            return duplicate
        }
        insert(copy, at: index + 1)
    }

    private func duplicate(_ pane: any WorkspacePane) -> any WorkspacePane {
        guard let viewer = pane as? FileViewerPane else {
            return makeTerminalPane(workingDirectory: pane.workingDirectory)
        }
        return makeViewerPane(url: viewer.url, line: nil, isPreview: false)
    }

    public func cyclePane(forward: Bool) {
        guard let tab = currentTab else { return }
        let panes = tab.panes
        guard panes.count > 1, let current = tab.currentPane, let index = panes.firstIndex(where: { $0 === current })
        else { return }
        panes[(index + (forward ? 1 : panes.count - 1)) % panes.count].focus()
    }

    public func toggleSidebar() {
        guard let item = (split ?? installSidebar()).splitViewItems.first else { return }
        let opening = item.isCollapsed
        sidebar.isVisible = opening
        refreshSidebar()
        item.animator().isCollapsed = !opening
        updateTabBarInset(sidebarOpen: opening)
        if !opening { focusActivePane() }
    }

    public func searchFiles() {
        showSidebar(.files)
        sidebar.focusFileSearch()
    }

    public func showSidebar(_ section: SidebarSection) {
        if split?.splitViewItems.first?.isCollapsed ?? true { toggleSidebar() }
        sidebar.show(section)
    }

    public func showFind() { find(.showFindInterface) { $0.showFind() } }
    public func findNext() { find(.nextMatch) { $0.findNext() } }
    public func findPrevious() { find(.previousMatch) { $0.findPrevious() } }

    private func find(_ action: NSTextFinder.Action, inTerminal: (TerminalPane) -> Void) {
        if let viewer = activePane as? FileViewerPane {
            if !viewer.performFind(action) { NSSound.beep() }
        } else if let activeTerminal {
            inTerminal(activeTerminal)
        }
    }
    public func showHistory() { activeTerminal?.showHistory() }

    public func perform(_ action: TerminalAction) { activeTerminal?.perform(action) }
    public func type(_ text: String) {
        guard let terminal = terminalForDelivery() else { return NSSound.beep() }
        terminal.focus()
        terminal.type(text)
    }

    public func run(_ text: String) {
        guard let terminal = terminalForDelivery() else { return NSSound.beep() }
        terminal.focus()
        terminal.run(text)
    }

    private func terminalForDelivery() -> TerminalPane? {
        if let targetTerminal { return targetTerminal }
        let candidates = tabs.indices.sorted { abs($0 - selectedTab) < abs($1 - selectedTab) }
        for index in candidates {
            guard let terminal = tabs[index].panes.lazy.compactMap({ $0 as? TerminalPane }).first else { continue }
            showTab(index)
            return terminal
        }
        return nil
    }

    public func zoomActiveDocument(_ step: DocumentZoom) -> Bool {
        (activePane as? FileViewerPane)?.zoom(step) ?? false
    }

    public func saveActiveDocument() { (activePane as? FileViewerPane)?.save() }

    public func openFile(_ url: URL, line: Int? = nil, inNewTab: Bool = false) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return
        }
        if isDirectory.boolValue {
            addTab(workingDirectory: url.path)
            return
        }
        let resolved = url.resolvingSymlinksInPath()
        for (index, tab) in tabs.enumerated() {
            guard
                let existing = tab.panes.compactMap({ $0 as? FileViewerPane })
                    .first(where: { $0.url == url || $0.url.resolvingSymlinksInPath() == resolved })
            else { continue }
            showTab(index)
            tab.activePane = existing
            if inNewTab { existing.keepOpen() }
            existing.reveal(line: line)
            existing.focus()
            refreshChrome()
            return
        }
        let viewer = makeViewerPane(url: url, line: line, isPreview: !inNewTab)
        guard !inNewTab, let (tab, replaceable) = replaceableViewer() else {
            insertTab(with: viewer)
            return
        }
        tab.container.replace(replaceable, with: viewer)
        replaceable.terminate()
        DispatchQueue.main.async { withExtendedLifetime(replaceable) {} }
        tab.activePane = viewer
        tabs.firstIndex { $0 === tab }.map(showTab)
    }

    private func replaceableViewer() -> (tab: WorkspaceTab, viewer: FileViewerPane)? {
        for tab in [currentTab].compactMap({ $0 }) + tabs {
            for case let viewer as FileViewerPane in tab.panes where viewer.isReplaceable { return (tab, viewer) }
        }
        return nil
    }

    private func makeViewerPane(url: URL, line: Int?, isPreview: Bool) -> FileViewerPane {
        let viewer = FileViewerPane(url: url, line: line, font: services.editorFont, isPreview: isPreview)
        viewer.paneDelegate = self
        return viewer
    }

    public func applyConfig(_ config: AppConfig) {
        statusBar.isHidden = !config.statusBar
        statusBarEnabled = config.statusBar
        statusHeight?.constant = config.statusBar ? StatusBarView.height : 0
        tabs.flatMap(\.panes).compactMap { $0 as? TerminalPane }.forEach { $0.applyConfig(config) }
        tabs.flatMap(\.panes).compactMap { $0 as? FileViewerPane }.forEach { $0.applyFont(services.editorFont) }
    }

    private func installContent(in window: NSWindow) {
        let content = NSView()
        content.wantsLayer = true
        workspace.view = content
        tabHost.wantsLayer = true
        for view in [tabHost, statusBar, tabBar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let statusHeight = statusBar.heightAnchor.constraint(equalToConstant: StatusBarView.height)
        let tabBarHeight = tabBar.heightAnchor.constraint(equalToConstant: TabBarView.height)
        self.tabBarHeight = tabBarHeight
        self.statusHeight = statusHeight
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: content.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tabBarHeight,
            tabHost.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            tabHost.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tabHost.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tabHost.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusHeight,
        ])
        tabBar.leadingInset = Self.trafficLightsInset
        tabBar.onSelect = { [weak self] index in self?.selectTab(at: index) }
        tabBar.onClose = { [weak self] index in self?.closeTab(at: index) }
        tabBar.onMove = { [weak self] from, to in self?.moveTab(from: from, to: to) }
        tabBar.onAction = { [weak self] action, index in self?.perform(action, onTabAt: index) }
        tabBar.onNewTab = { [weak self] in self?.newTab() }
        tabBar.onToggleSidebar = { [weak self] in self?.toggleSidebar() }
        window.contentViewController = workspace
        window.setContentSize(Self.initialSize)
    }

    private func makeSidebar() -> SidebarViewController {
        let controller = SidebarViewController(palette: AppTheme.palette, scale: AppTheme.sidebarScale)
        controller.onOpenFile = { [weak self] url, inNewTab in self?.openFile(url, inNewTab: inNewTab) }
        controller.onInsertText = { [weak self] text in
            self?.activeTerminal?.type(text)
            self?.focusActivePane()
        }
        controller.onChangeDirectory = { [weak self] path in
            self?.activeTerminal?.changeDirectory(to: path) ?? false
        }
        return controller
    }

    private func installSidebar() -> NSSplitViewController {
        let controller = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = SidebarViewController.minimumWidth
        sidebarItem.maximumThickness = SidebarViewController.maximumWidth
        sidebarItem.canCollapse = true
        sidebarItem.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        controller.splitView.isVertical = true
        controller.splitView.dividerStyle = .thin
        controller.addSplitViewItem(sidebarItem)
        controller.addSplitViewItem(NSSplitViewItem(viewController: workspace))
        if let window {
            let frame = window.frame
            window.contentViewController = controller
            window.setFrame(frame, display: false)
        }
        controller.splitView.layoutSubtreeIfNeeded()
        controller.splitView.setPosition(SidebarViewController.width, ofDividerAt: 0)
        sidebarItem.isCollapsed = true
        split = controller
        return controller
    }

    private func updateTabBarInset(sidebarOpen: Bool) {
        let fullScreen = window?.styleMask.contains(.fullScreen) ?? false
        tabBar.leadingInset = sidebarOpen || fullScreen ? Self.compactInset : Self.trafficLightsInset
    }

    private func addTab(workingDirectory: String?) {
        insertTab(with: makeTerminalPane(workingDirectory: workingDirectory))
    }

    private func insertTab(with pane: any WorkspacePane) {
        let tab = WorkspaceTab()
        tab.container.setRoot(pane)
        tab.activePane = pane
        insert(tab, at: tabs.isEmpty ? 0 : selectedTab + 1)
    }

    private func insert(_ tab: WorkspaceTab, at position: Int) {
        tabs.insert(tab, at: position)
        showTab(position)
    }

    private func showTab(_ index: Int) {
        selectedTab = index
        guard let tab = currentTab else { return }
        if tab.container.superview !== tabHost {
            tabHost.subviews.forEach { $0.removeFromSuperview() }
            tab.container.frame = tabHost.bounds
            tab.container.autoresizingMask = [.width, .height]
            tabHost.addSubview(tab.container)
        }
        refreshChrome()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentTab === tab else { return }
            tab.currentPane?.focus()
        }
    }

    private func moveTab(from: Int, to: Int) {
        guard tabs.indices.contains(from), tabs.indices.contains(to) else { return }
        let selected = currentTab
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
        selectedTab = selected.flatMap { current in tabs.firstIndex { $0 === current } } ?? 0
        refreshChrome()
    }

    private func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let tab = tabs[index]
        confirmClose(of: tab.panes, scope: tabs.count == 1 ? .window : .tab) { [weak self] in
            guard let self, let position = self.tabs.firstIndex(where: { $0 === tab }) else { return }
            tab.panes.forEach { $0.terminate() }
            self.discardTab(at: position)
        }
    }

    private func perform(_ action: TabAction, onTabAt index: Int) {
        guard tabs.indices.contains(index) else { return }
        switch action {
        case .duplicate: duplicateTab(at: index)
        case .keepOpen:
            for case let viewer as FileViewerPane in tabs[index].panes { viewer.keepOpen() }
            refreshChrome()
        case .close: closeTab(at: index)
        case .closeOthers: closeTabs(tabs.indices.filter { $0 != index }.map { tabs[$0] })
        case .closeToTheRight: closeTabs(Array(tabs[(index + 1)...]))
        }
    }

    private func closeTabs(_ closing: [WorkspaceTab]) {
        guard !closing.isEmpty else { return }
        confirmClose(of: closing.flatMap(\.panes), scope: .tabs(closing.count)) { [weak self] in
            for tab in closing {
                guard let self, let position = self.tabs.firstIndex(where: { $0 === tab }) else { continue }
                tab.panes.forEach { $0.terminate() }
                self.discardTab(at: position)
            }
        }
    }

    private func discardTab(at index: Int) {
        let wasSelected = index == selectedTab
        let tab = tabs.remove(at: index)
        tab.panes.forEach { lastCommandSeen[ObjectIdentifier($0)] = nil }
        tab.container.removeFromSuperview()
        guard !tabs.isEmpty else {
            closeConfirmed = true
            window?.close()
            return
        }
        guard wasSelected else {
            if index < selectedTab { selectedTab -= 1 }
            refreshChrome()
            return
        }
        showTab(min(index, tabs.count - 1))
    }

    private func confirmClose(of panes: [any WorkspacePane], scope: CloseScope, then action: @escaping () -> Void) {
        let unsaved = panes.compactMap(\.unsavedDocumentName)
        let running = panes.compactMap(\.runningProcessName)
        let window = self.window
        let proceed = { CloseConfirmation.confirm(scope, runningProcesses: running, in: window, then: action) }
        guard !unsaved.isEmpty else {
            proceed()
            return
        }
        CloseConfirmation.confirmDiscard(documents: unsaved, in: window, then: proceed)
    }

    private func observeFocus(in window: NSWindow) {
        focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
            var view = window.firstResponder as? NSView
            while let current = view, !(current is any WorkspacePane) { view = current.superview }
            if let pane = view as? any WorkspacePane { self?.paneDidBecomeFocused(pane) }
        }
    }

    private func makeTerminalPane(workingDirectory requested: String?) -> TerminalPane {
        let workingDirectory = Self.launchDirectory(requested)
        let surface = engine.makeSurface(workingDirectory: workingDirectory)
        let pane = TerminalPane(surface: surface, workingDirectory: workingDirectory, services: services)
        pane.paneDelegate = self
        return pane
    }

    static func launchDirectory(_ requested: String?, home: String = NSHomeDirectory()) -> String {
        var isDirectory: ObjCBool = false
        guard let requested, FileManager.default.fileExists(atPath: requested, isDirectory: &isDirectory),
            isDirectory.boolValue
        else { return home }
        return URL(fileURLWithPath: requested, isDirectory: true).standardizedFileURL.path
    }

    private func tab(containing pane: any WorkspacePane) -> WorkspaceTab? {
        tabs.first { tab in tab.panes.contains { $0 === pane } }
    }

    private func remove(_ pane: any WorkspacePane) {
        guard let tab = tab(containing: pane), let tabIndex = tabs.firstIndex(where: { $0 === tab }) else { return }
        let index = tab.panes.firstIndex { $0 === pane } ?? 0
        let wasActive = tab.activePane === pane
        lastCommandSeen[ObjectIdentifier(pane)] = nil
        if tab.container.remove(pane) {
            discardTab(at: tabIndex)
            return
        }
        if wasActive {
            let remaining = tab.panes
            let next = remaining[min(index, remaining.count - 1)]
            tab.activePane = next
            if tab === currentTab { next.focus() }
        }
        refreshChrome()
    }

    private func applyTheme() {
        guard let window else { return }
        window.appearance = AppTheme.appearance
        window.backgroundColor = AppTheme.background
        workspace.view.layer?.backgroundColor = AppTheme.background.cgColor
        tabHost.layer?.backgroundColor = AppTheme.background.cgColor
        tabBarHeight?.constant = TabBarView.height
        statusHeight?.constant = statusBarEnabled ? StatusBarView.height : 0
        tabBar.applyTheme()
        statusBar.applyTheme()
        tabs.forEach { tab in
            tab.container.applyTheme()
            tab.panes.forEach { $0.applyTheme() }
        }
        if split != nil {
            sidebar.apply(palette: AppTheme.palette)
            scheduleSidebarScale()
        }
    }

    private func scheduleSidebarScale() {
        sidebarScaleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.sidebar.apply(scale: AppTheme.sidebarScale) }
        sidebarScaleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sidebarScaleDelay, execute: work)
    }

    private func refreshChrome() {
        guard !chromeRefreshScheduled else { return }
        chromeRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.chromeRefreshScheduled = false
            self.performChromeRefresh()
        }
    }

    private func performChromeRefresh() {
        tabBar.update(items: tabs.map(\.item), selected: selectedTab)
        let pane = activePane
        branches.track(Set(tabs.flatMap(\.panes).compactMap(\.workingDirectory)))
        window?.title = pane?.title ?? "terminal-h"
        statusBar.update(
            StatusInfo(
                directory: TabLabel.abbreviated(pane?.workingDirectory, home: NSHomeDirectory()),
                branch: branches.branch(for: pane?.workingDirectory), activity: pane?.activity ?? ShellActivity()))
        refreshSidebar()
    }

    private func branchDidChange(in directory: String, from old: String?, to new: String?) {
        if let old, let new {
            for case let terminal as TerminalPane in tabs.flatMap(\.panes) where terminal.workingDirectory == directory
            {
                terminal.branchDidChange(from: old, to: new)
            }
        }
        refreshChrome()
    }

    private func refreshSidebar() {
        guard split != nil, sidebar.isVisible, let pane = activePane else { return }
        sidebar.update(
            SidebarContext(
                workingDirectory: pane.workingDirectory,
                terminalProcessIDs: tabs.flatMap(\.panes).compactMap(\.shellProcessID),
                paneID: ObjectIdentifier(pane).hashValue, documentPath: (pane as? FileViewerPane)?.url.path))
    }

    func paneDidChange(_ pane: any WorkspacePane) {
        let key = ObjectIdentifier(pane)
        if let commandID = pane.activity.lastCommandID, lastCommandSeen[key] != commandID {
            lastCommandSeen[key] = commandID
            branches.refresh()
        }
        refreshChrome()
    }

    func paneDidTerminate(_ pane: any WorkspacePane) {
        DispatchQueue.main.async { [weak self, weak pane] in
            guard let pane, pane.superview != nil else { return }
            self?.remove(pane)
        }
    }

    func paneDidBecomeFocused(_ pane: any WorkspacePane) {
        guard let tab = tab(containing: pane) else { return }
        tab.activePane = pane
        refreshChrome()
    }

    func pane(_ pane: any WorkspacePane, openFile url: URL, line: Int?, inNewTab: Bool) {
        openFile(url, line: line, inNewTab: inNewTab)
    }

    func pane(_ pane: any WorkspacePane, openFile url: URL, anchor: String?, inNewTab: Bool) {
        openFile(url, inNewTab: inNewTab)
        guard let anchor, let viewer = activePane as? FileViewerPane,
            viewer.url.resolvingSymlinksInPath() == url.resolvingSymlinksInPath()
        else { return }
        viewer.reveal(anchor: anchor)
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !closeConfirmed else { return true }
        let panes = tabs.flatMap(\.panes)
        guard panes.contains(where: { $0.runningProcessName != nil || $0.unsavedDocumentName != nil }) else {
            return true
        }
        confirmClose(of: panes, scope: .window) { [weak self, weak sender] in
            self?.closeConfirmed = true
            sender?.close()
        }
        return false
    }

    public func windowWillClose(_ notification: Notification) {
        tabs.flatMap(\.panes).forEach { $0.terminate() }
        if split != nil { sidebar.isVisible = false }
        onClose?(self)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
        branches.refresh()
        refreshChrome()
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        updateTabBarInset(sidebarOpen: !(split?.splitViewItems.first?.isCollapsed ?? true))
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        updateTabBarInset(sidebarOpen: !(split?.splitViewItems.first?.isCollapsed ?? true))
    }
}
