import AppKit
import TerminalCore

public final class SidebarViewController: NSViewController {
    public static let width: CGFloat = 320
    public static let minimumWidth: CGFloat = 200
    public static let maximumWidth: CGFloat = 460

    private enum Layout {
        static let titleBarInset: CGFloat = 38
        static let headerSpacing: CGFloat = 8
        static let contentSpacing: CGFloat = 8
        static let initialHeight: CGFloat = 600
    }

    public var onOpenFile: ((_ url: URL, _ inNewTab: Bool) -> Void)?
    public var onInsertText: ((String) -> Void)?
    public var onChangeDirectory: ((String) -> Bool)?

    public var isVisible = true {
        didSet {
            guard isVisible != oldValue else { return }
            refreshActivity()
        }
    }

    public private(set) var context = SidebarContext.empty
    public private(set) var section: SidebarSection = .files

    private var palette: ThemePalette
    private let tabBar: SidebarTabBar
    private let titleLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.titleFontSize, weight: .semibold))
    private let content = NSView()
    private let divider = NSBox()
    private var panels: [SidebarSection: SidebarPanelController] = [:]
    private var isOnScreen = false
    private var appliedScale: CGFloat
    private var observedWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []

    public init(palette: ThemePalette, scale: CGFloat = 1) {
        self.palette = palette
        appliedScale = scale
        PanelStyle.scale = scale
        tabBar = SidebarTabBar(palette: palette)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    public override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: Layout.initialHeight))
        root.wantsLayer = true
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.onSelect = { [weak self] section in self?.show(section) }
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = PanelStyle.font(PanelStyle.titleFontSize, weight: .semibold)
        divider.boxType = .custom
        divider.borderWidth = 0
        divider.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        [tabBar, titleLabel, divider, content].forEach(root.addSubview)
        let inset = PanelStyle.inset
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: root.topAnchor, constant: Layout.titleBarInset),
            tabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset - 4),
            tabBar.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -inset),
            titleLabel.centerYAnchor.constraint(equalTo: tabBar.centerYAnchor),
            titleLabel.leadingAnchor.constraint(
                greaterThanOrEqualTo: tabBar.trailingAnchor, constant: Layout.headerSpacing),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            divider.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: Layout.contentSpacing),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            content.topAnchor.constraint(equalTo: divider.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        applyChrome()
        install(section)
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        isOnScreen = true
        observeVisibility(of: view.window)
        refreshActivity()
    }

    public override func viewDidDisappear() {
        super.viewDidDisappear()
        isOnScreen = false
        refreshActivity()
    }

    private var isWindowVisible: Bool {
        guard let window = view.window, !NSApp.isHidden, window.isVisible, !window.isMiniaturized else {
            return false
        }
        return window.occlusionState.contains(.visible) && !view.isHiddenOrHasHiddenAncestor
    }

    private func observeVisibility(of window: NSWindow?) {
        guard window !== observedWindow else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        observedWindow = window
        guard let window else { return }
        let center = NotificationCenter.default
        let refresh: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshActivity() }
        }
        let reappear: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.view.window != nil, !self.view.isHiddenOrHasHiddenAncestor { self.isOnScreen = true }
                self.refreshActivity()
            }
        }
        observers = [
            center.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main, using: reappear),
            center.addObserver(
                forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main, using: refresh),
            center.addObserver(
                forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main, using: reappear),
            center.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main, using: refresh),
            center.addObserver(
                forName: NSApplication.didUnhideNotification, object: nil, queue: .main, using: reappear),
        ]
    }

    public func update(_ newContext: SidebarContext) {
        guard newContext != context else { return }
        context = newContext
        panels.values.forEach { $0.update(newContext) }
    }

    public func apply(palette newPalette: ThemePalette) {
        guard newPalette != palette else { return }
        palette = newPalette
        guard isViewLoaded else { return }
        applyChrome()
        tabBar.apply(palette: newPalette)
        panels.values.forEach { $0.apply(palette: newPalette) }
    }

    public func apply(scale: CGFloat) {
        guard abs(scale - appliedScale) > 0.001 else { return }
        appliedScale = scale
        PanelStyle.scale = scale
        guard isViewLoaded else { return }
        titleLabel.font = PanelStyle.font(PanelStyle.titleFontSize, weight: .semibold)
        panels.values.forEach { panel in
            panel.setActive(false)
            panel.view.removeFromSuperview()
            panel.removeFromParent()
        }
        panels.removeAll()
        install(section)
        refreshActivity()
    }

    public func show(_ newSection: SidebarSection) {
        guard newSection != section || panels[newSection] == nil else { return }
        panels[section]?.setActive(false)
        section = newSection
        guard isViewLoaded else { return }
        install(newSection)
        refreshActivity()
    }

    public func focusFileSearch() {
        guard isViewLoaded, let files = panels[.files] as? FilesPanelController else { return }
        files.focusSearch()
    }

    private func install(_ section: SidebarSection) {
        tabBar.select(section)
        titleLabel.stringValue = section.title
        content.subviews.forEach { $0.removeFromSuperview() }
        let panel = panels[section] ?? makePanel(section)
        panels[section] = panel
        panel.view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(panel.view)
        NSLayoutConstraint.activate([
            panel.view.topAnchor.constraint(equalTo: content.topAnchor),
            panel.view.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            panel.view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            panel.view.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    private func makePanel(_ section: SidebarSection) -> SidebarPanelController {
        let actions = SidebarActions(
            openFile: { [weak self] url, inNewTab in self?.onOpenFile?(url, inNewTab) },
            insertText: { [weak self] text in self?.onInsertText?(text) },
            changeDirectory: { [weak self] path in self?.onChangeDirectory?(path) ?? false })
        let panel: SidebarPanelController =
            switch section {
            case .files: FilesPanelController(palette: palette, actions: actions)
            case .system: SystemPanelController(palette: palette)
            case .processes: ProcessesPanelController(palette: palette)
            case .apps: AppsPanelController(palette: palette)
            }
        addChild(panel)
        panel.update(context)
        return panel
    }

    private func refreshActivity() {
        let active = isVisible && isOnScreen && isWindowVisible
        for (key, panel) in panels {
            panel.setActive(active && key == section)
        }
    }

    private func applyChrome() {
        view.appearance = PanelStyle.appearance(for: palette)
        view.layer?.backgroundColor = NSColor(panel: palette.chrome).cgColor
        titleLabel.textColor = NSColor(panel: palette.foreground)
        divider.fillColor = NSColor(panel: palette.divider)
    }
}
