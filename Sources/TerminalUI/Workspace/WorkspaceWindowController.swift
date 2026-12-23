import AppKit
import InterfaceKit
import TerminalCore
import TerminalEngine
import TerminalPanels

public final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, WorkspacePaneDelegate {
    private static let initialSize = NSSize(width: 1100, height: 700)
    private static let minimumSize = NSSize(width: 420, height: 260)
    private static let trafficLightsInset: CGFloat = 80
    private static let compactInset: CGFloat = 12

    private let engine: TerminalEngine
    let services: WorkspaceServices
    private let workspace = NSViewController()
    private let tabBar = TabBarView()
    let tabHost = NSView()
    private let statusBar = StatusBarView()
    private var statusHeight: NSLayoutConstraint?
    private var tabBarHeight: NSLayoutConstraint?
    private var statusBarEnabled = true
    private let sidebar = SidebarHost()
    var tabs = TabCollection()
    private var focusObservation: NSKeyValueObservation?
    private var themeObserver: NSObjectProtocol?
    var closeConfirmed = false
    private let branches = GitBranchMonitor()
    private var chromeRefreshScheduled = false
    var lastCommandSeen: [ObjectIdentifier: Int] = [:]

    public var onClose: ((WorkspaceWindowController) -> Void)?
    public var onBecomeKey: ((WorkspaceWindowController) -> Void)?

    public var activeWorkingDirectory: String? { tabs.current?.currentPane?.workingDirectory }

    public var runningProcesses: [String] { tabs.panes.compactMap(\.runningProcessName) }

    public var unsavedDocuments: [String] { tabs.panes.compactMap(\.unsavedDocumentName) }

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
        connectSidebar()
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

    var activePane: (any WorkspacePane)? { tabs.current?.currentPane }

    private var activeTerminal: TerminalPane? { activePane as? TerminalPane }

    private var targetTerminal: TerminalPane? {
        activeTerminal ?? tabs.current?.firstTerminal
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

    public func split(_ direction: SplitDirection) {
        guard let tab = tabs.current, let pane = tab.currentPane else { return }
        let newPane = makeTerminalPane(workingDirectory: pane.workingDirectory)
        tab.container.split(pane, direction: direction, adding: newPane)
        tab.activePane = newPane
        refreshChrome()
        DispatchQueue.main.async { newPane.focus() }
    }

    public func cyclePane(forward: Bool) {
        guard let tab = tabs.current else { return }
        let panes = tab.panes
        guard panes.count > 1, let current = tab.currentPane, let index = panes.firstIndex(where: { $0 === current })
        else { return }
        panes[(index + (forward ? 1 : panes.count - 1)) % panes.count].focus()
    }

    public func toggleSidebar() {
        let opened = sidebar.toggle(in: window, beside: workspace, onOpening: refreshSidebar)
        updateTabBarInset(sidebarOpen: opened)
        if !opened { focusActivePane() }
    }

    public func searchFiles() {
        showSidebar(.files)
        sidebar.focusFileSearch()
    }

    public func showSidebar(_ section: SidebarSection) {
        if !sidebar.isOpen { toggleSidebar() }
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
        for tab in tabs.nearestToSelection {
            guard let terminal = tab.firstTerminal else { continue }
            tabs.index(of: tab).map(showTab)
            return terminal
        }
        return nil
    }

    public func applyConfig(_ config: AppConfig) {
        statusBar.isHidden = !config.statusBar
        statusBarEnabled = config.statusBar
        statusHeight?.constant = config.statusBar ? StatusBarView.height : 0
        tabs.panes.compactMap { $0 as? TerminalPane }.forEach { $0.applyConfig(config) }
        tabs.panes.compactMap { $0 as? FileViewerPane }.forEach { $0.applyFont(services.editorFont) }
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

    private func updateTabBarInset(sidebarOpen: Bool) {
        let fullScreen = window?.styleMask.contains(.fullScreen) ?? false
        tabBar.leadingInset = sidebarOpen || fullScreen ? Self.compactInset : Self.trafficLightsInset
    }

    private func observeFocus(in window: NSWindow) {
        focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
            var view = window.firstResponder as? NSView
            while let current = view, !(current is any WorkspacePane) { view = current.superview }
            if let pane = view as? any WorkspacePane { self?.paneDidBecomeFocused(pane) }
        }
    }

    func makeTerminalPane(workingDirectory requested: String?) -> TerminalPane {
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
        tabs.tabs.forEach { tab in
            tab.container.applyTheme()
            tab.panes.forEach { $0.applyTheme() }
        }
        sidebar.applyTheme()
    }

    func refreshChrome() {
        guard !chromeRefreshScheduled else { return }
        chromeRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.chromeRefreshScheduled = false
            self.performChromeRefresh()
        }
    }

    private func performChromeRefresh() {
        tabBar.update(items: tabs.tabs.map(\.item), selected: tabs.selectedIndex)
        let pane = activePane
        branches.track(Set(tabs.panes.compactMap(\.workingDirectory)))
        window?.title = pane?.title ?? "terminal-h"
        statusBar.update(
            StatusInfo(
                directory: TabLabel.abbreviated(pane?.workingDirectory, home: NSHomeDirectory()),
                branch: branches.branch(for: pane?.workingDirectory), activity: pane?.activity ?? ShellActivity()))
        refreshSidebar()
    }

    private func branchDidChange(in directory: String, from old: String?, to new: String?) {
        if let old, let new {
            for case let terminal as TerminalPane in tabs.panes where terminal.workingDirectory == directory {
                terminal.branchDidChange(from: old, to: new)
            }
        }
        refreshChrome()
    }

    private func refreshSidebar() {
        sidebar.update(sidebarContext)
    }

    private var sidebarContext: SidebarContext? {
        guard let pane = activePane else { return nil }
        return SidebarContext(
            workingDirectory: pane.workingDirectory,
            terminalProcessIDs: tabs.panes.compactMap(\.shellProcessID),
            paneID: ObjectIdentifier(pane).hashValue, documentPath: (pane as? FileViewerPane)?.url.path)
    }

    private func connectSidebar() {
        sidebar.onOpenFile = { [weak self] url, inNewTab in self?.openFile(url, inNewTab: inNewTab) }
        sidebar.onInsertText = { [weak self] text in
            self?.activeTerminal?.type(text)
            self?.focusActivePane()
        }
        sidebar.onChangeDirectory = { [weak self] path in
            self?.activeTerminal?.changeDirectory(to: path) ?? false
        }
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
        guard let tab = tabs.tab(containing: pane) else { return }
        tab.activePane = pane
        refreshChrome()
    }

    public func windowWillClose(_ notification: Notification) {
        tabs.panes.forEach { $0.terminate() }
        sidebar.close()
        onClose?(self)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
        branches.refresh()
        refreshChrome()
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        updateTabBarInset(sidebarOpen: sidebar.isOpen)
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        updateTabBarInset(sidebarOpen: sidebar.isOpen)
    }
}
