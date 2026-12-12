import AppKit
import TerminalEngine
import TerminalPanels

public final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, WorkspacePaneDelegate {
    private static let initialSize = NSSize(width: 1000, height: 640)
    private static let minimumSize = NSSize(width: 360, height: 220)
    private static let tabbingIdentifier = "terminal-h"

    private let engine: TerminalEngine
    private let container = PaneContainer()
    private let workspace = NSViewController()
    private lazy var sidebar = SidebarViewController(palette: AppTheme.palette)
    private var split: NSSplitViewController?
    private weak var activePane: (any WorkspacePane)?
    private var focusObservation: NSKeyValueObservation?
    private var closeConfirmed = false

    public var onClose: ((WorkspaceWindowController) -> Void)?
    public var onBecomeKey: ((WorkspaceWindowController) -> Void)?

    public var activeWorkingDirectory: String? { activePane?.workingDirectory }

    public var runningProcesses: [String] { container.panes.compactMap(\.runningProcessName) }

    public init(engine: TerminalEngine, workingDirectory: String?) {
        self.engine = engine
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = Self.tabbingIdentifier
        window.titlebarAppearsTransparent = true
        window.backgroundColor = AppTheme.background
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = Self.minimumSize
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self
        installContent(in: window)

        let pane = makePane(workingDirectory: workingDirectory)
        container.setRoot(pane)
        activePane = pane
        window.title = pane.title
        refreshSidebar()
        observeFocus(in: window)
    }

    required init?(coder: NSCoder) { nil }

    public func focusActivePane() {
        (activePane ?? container.panes.first)?.focus()
    }

    public func split(_ direction: SplitDirection) {
        guard let pane = activePane ?? container.panes.first else { return }
        let newPane = makePane(workingDirectory: pane.workingDirectory)
        container.split(pane, direction: direction, adding: newPane)
        activePane = newPane
        refreshSidebar()
        DispatchQueue.main.async { newPane.focus() }
    }

    public func closeActivePane() {
        guard let pane = activePane ?? container.panes.first else {
            window?.close()
            return
        }
        let running = pane.runningProcessName.map { [$0] } ?? []
        CloseConfirmation.confirm(.pane, runningProcesses: running, in: window) { [weak self, weak pane] in
            guard let self, let pane, pane.superview != nil else { return }
            pane.terminate()
            self.remove(pane)
        }
    }

    public func cyclePane(forward: Bool) {
        let panes = container.panes
        guard panes.count > 1, let current = activePane, let index = panes.firstIndex(where: { $0 === current })
        else { return }
        let step = forward ? 1 : panes.count - 1
        panes[(index + step) % panes.count].focus()
    }

    public func toggleSidebar() {
        guard let item = (split ?? installSidebar()).splitViewItems.first else { return }
        refreshSidebar()
        item.animator().isCollapsed.toggle()
        if item.isCollapsed { focusActivePane() }
    }

    public func perform(_ action: TerminalAction) { activeTerminal?.perform(action) }
    public func type(_ text: String) { activeTerminal?.type(text) }
    public func run(_ text: String) { activeTerminal?.run(text) }

    private var activeTerminal: TerminalPane? { activePane as? TerminalPane }

    private func installContent(in window: NSWindow) {
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = AppTheme.background.cgColor
        workspace.view = content
        container.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(container)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            container.topAnchor.constraint(equalTo: content.safeAreaLayoutGuide.topAnchor),
        ])
        window.contentViewController = workspace
        window.setContentSize(Self.initialSize)
    }

    private func installSidebar() -> NSSplitViewController {
        let controller = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = SidebarViewController.minimumWidth
        sidebarItem.maximumThickness = SidebarViewController.maximumWidth
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = true
        controller.splitView.isVertical = true
        controller.splitView.dividerStyle = .thin
        controller.addSplitViewItem(sidebarItem)
        controller.addSplitViewItem(NSSplitViewItem(viewController: workspace))
        if let window {
            let frame = window.frame
            window.contentViewController = controller
            window.setFrame(frame, display: false)
        }
        split = controller
        return controller
    }

    private func observeFocus(in window: NSWindow) {
        focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
            var view = window.firstResponder as? NSView
            while let current = view, !(current is any WorkspacePane) { view = current.superview }
            if let pane = view as? any WorkspacePane { self?.paneDidBecomeFocused(pane) }
        }
    }

    private func makePane(workingDirectory: String?) -> TerminalPane {
        let surface = engine.makeSurface(workingDirectory: workingDirectory)
        let pane = TerminalPane(surface: surface, workingDirectory: workingDirectory)
        pane.paneDelegate = self
        return pane
    }

    private func remove(_ pane: any WorkspacePane) {
        let index = container.panes.firstIndex { $0 === pane } ?? 0
        if container.remove(pane) {
            closeConfirmed = true
            window?.close()
            return
        }
        let remaining = container.panes
        let next = remaining[min(index, remaining.count - 1)]
        activePane = next
        next.focus()
        window?.title = next.title
        refreshSidebar()
    }

    private func refreshSidebar() {
        guard split != nil, let pane = activePane else { return }
        sidebar.update(
            SidebarContext(
                title: pane.title, workingDirectory: pane.workingDirectory, runningProcess: pane.runningProcessName))
    }

    func paneDidChange(_ pane: any WorkspacePane) {
        guard pane === activePane else { return }
        window?.title = pane.title
        refreshSidebar()
    }

    func paneDidTerminate(_ pane: any WorkspacePane) {
        DispatchQueue.main.async { [weak self, weak pane] in
            guard let pane, pane.superview != nil else { return }
            self?.remove(pane)
        }
    }

    func paneDidBecomeFocused(_ pane: any WorkspacePane) {
        activePane = pane
        window?.title = pane.title
        refreshSidebar()
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !closeConfirmed else { return true }
        let running = runningProcesses
        guard !running.isEmpty else { return true }
        CloseConfirmation.confirm(.window, runningProcesses: running, in: sender) { [weak self, weak sender] in
            self?.closeConfirmed = true
            sender?.close()
        }
        return false
    }

    public func windowWillClose(_ notification: Notification) {
        container.panes.forEach { $0.terminate() }
        onClose?(self)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
        refreshSidebar()
    }
}
