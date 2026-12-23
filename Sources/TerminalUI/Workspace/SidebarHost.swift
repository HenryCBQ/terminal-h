import AppKit
import TerminalCore
import TerminalPanels

final class SidebarHost {
    private static let scaleDelay: TimeInterval = 0.35

    var onOpenFile: ((_ url: URL, _ inNewTab: Bool) -> Void)?
    var onInsertText: ((String) -> Void)?
    var onChangeDirectory: ((String) -> Bool)?
    private lazy var sidebar = makeSidebar()
    private var split: NSSplitViewController?
    private let scaling = Debouncer()

    var isOpen: Bool { split?.splitViewItems.first.map { !$0.isCollapsed } ?? false }

    func toggle(in window: NSWindow?, beside workspace: NSViewController, onOpening: () -> Void) -> Bool {
        let split = self.split ?? install(in: window, beside: workspace)
        guard let item = split.splitViewItems.first else { return false }
        let opening = item.isCollapsed
        sidebar.isVisible = opening
        if opening { onOpening() }
        item.animator().isCollapsed = !opening
        return opening
    }

    func show(_ section: SidebarSection) { sidebar.show(section) }

    func focusFileSearch() { sidebar.focusFileSearch() }

    func update(_ context: @autoclosure () -> SidebarContext?) {
        guard split != nil, sidebar.isVisible, let context = context() else { return }
        sidebar.update(context)
    }

    func applyTheme() {
        guard split != nil else { return }
        sidebar.apply(palette: AppTheme.palette)
        scaling.schedule(after: Self.scaleDelay) { [weak self] in
            self?.sidebar.apply(scale: AppTheme.sidebarScale)
        }
    }

    func close() {
        if split != nil { sidebar.isVisible = false }
    }

    private func makeSidebar() -> SidebarViewController {
        let controller = SidebarViewController(palette: AppTheme.palette, scale: AppTheme.sidebarScale)
        controller.onOpenFile = { [weak self] url, inNewTab in self?.onOpenFile?(url, inNewTab) }
        controller.onInsertText = { [weak self] text in
            self?.onInsertText?(text)
        }
        controller.onChangeDirectory = { [weak self] path in
            self?.onChangeDirectory?(path) ?? false
        }
        return controller
    }

    private func install(in window: NSWindow?, beside workspace: NSViewController) -> NSSplitViewController {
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
}
