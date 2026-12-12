import AppKit
import TerminalEngine

public final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, TerminalPaneDelegate {
    private static let initialSize = NSSize(width: 1000, height: 640)
    private static let minimumSize = NSSize(width: 360, height: 220)
    private static let tabbingIdentifier = "terminal-h"

    private let engine: TerminalEngine
    private let container = PaneContainer()
    private weak var activePane: TerminalPane?
    private var focusObservation: NSKeyValueObservation?

    public var onClose: ((WorkspaceWindowController) -> Void)?
    public var onBecomeKey: ((WorkspaceWindowController) -> Void)?

    public var activeWorkingDirectory: String? { activePane?.workingDirectory }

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
        installContainer(in: window)

        let pane = makePane(workingDirectory: workingDirectory)
        container.setRoot(pane)
        activePane = pane
        window.title = pane.title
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
        DispatchQueue.main.async { newPane.focus() }
    }

    public func closeActivePane() {
        guard let pane = activePane ?? container.panes.first else {
            window?.close()
            return
        }
        pane.terminate()
        remove(pane)
    }

    public func cyclePane(forward: Bool) {
        let panes = container.panes
        guard panes.count > 1, let current = activePane, let index = panes.firstIndex(of: current) else { return }
        let step = forward ? 1 : panes.count - 1
        panes[(index + step) % panes.count].focus()
    }

    public func perform(_ action: TerminalAction) { activePane?.perform(action) }
    public func type(_ text: String) { activePane?.type(text) }
    public func run(_ text: String) { activePane?.run(text) }

    private func installContainer(in window: NSWindow) {
        let content = NSView()
        window.contentView = content
        container.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(container)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            container.topAnchor.constraint(equalTo: content.safeAreaLayoutGuide.topAnchor),
        ])
    }

    private func observeFocus(in window: NSWindow) {
        focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
            var view = window.firstResponder as? NSView
            while let current = view, !(current is TerminalPane) { view = current.superview }
            if let pane = view as? TerminalPane { self?.paneDidBecomeFocused(pane) }
        }
    }

    private func makePane(workingDirectory: String?) -> TerminalPane {
        let surface = engine.makeSurface(workingDirectory: workingDirectory)
        let pane = TerminalPane(surface: surface, workingDirectory: workingDirectory)
        pane.delegate = self
        return pane
    }

    private func remove(_ pane: TerminalPane) {
        let index = container.panes.firstIndex(of: pane) ?? 0
        if container.remove(pane) {
            window?.close()
            return
        }
        let remaining = container.panes
        let next = remaining[min(index, remaining.count - 1)]
        activePane = next
        next.focus()
        window?.title = next.title
    }

    func paneDidUpdateTitle(_ pane: TerminalPane) {
        if pane === activePane { window?.title = pane.title }
    }

    func paneDidTerminate(_ pane: TerminalPane) {
        DispatchQueue.main.async { [weak self] in
            guard pane.superview != nil else { return }
            self?.remove(pane)
        }
    }

    func paneDidBecomeFocused(_ pane: TerminalPane) {
        activePane = pane
        window?.title = pane.title
    }

    public func windowWillClose(_ notification: Notification) {
        container.panes.forEach { $0.terminate() }
        onClose?(self)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
    }
}
