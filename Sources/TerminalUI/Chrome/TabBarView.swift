import AppKit
import InterfaceKit
import TerminalCore

final class TabBarView: NSView {
    static var height: CGFloat { AppTheme.size(36) }

    private enum Layout {
        static var tabHeight: CGFloat { AppTheme.size(26) }
        static var minimumTabWidth: CGFloat { AppTheme.size(64) }
        static var maximumTabWidth: CGFloat { AppTheme.size(220) }
        static let spacing: CGFloat = 4
        static var buttonSize: CGFloat { AppTheme.size(24) }
        static let trailingInset: CGFloat = 10
        static let animation: TimeInterval = 0.12
    }

    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onMove: ((Int, Int) -> Void)?
    var onAction: ((TabAction, Int) -> Void)?
    var onNewTab: (() -> Void)?
    var onToggleSidebar: (() -> Void)?

    var leadingInset: CGFloat = 80 {
        didSet { needsLayout = true }
    }

    private var items: [TabItem] = []
    private var selected = 0
    private var buttons: [TabButton] = []
    private let strip = TabStripView()
    private var offset: CGFloat = 0
    private let addButton = SymbolButton(symbol: "plus", help: "Nueva pestaña (⌘T)")
    private let overflowButton = SymbolButton(symbol: "chevron.down", help: "Todas las pestañas")
    private let sidebarButton = SymbolButton(symbol: "sidebar.left", help: "Barra lateral (⌘B)")
    private var dragging: (button: TabButton, offset: CGFloat)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        addButton.onClick = { [weak self] in self?.onNewTab?() }
        sidebarButton.onClick = { [weak self] in self?.onToggleSidebar?() }
        overflowButton.onClick = { [weak self] in self?.showAllTabs() }
        overflowButton.isHidden = true
        addSubview(strip)
        addSubview(addButton)
        addSubview(overflowButton)
        addSubview(sidebarButton)
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
            return
        }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let strip = stripLayout()
        guard strip.overflows else { return super.scrollWheel(with: event) }
        let delta =
            abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        offset = CGFloat(strip.clamped(Double(offset - delta * scale)))
        placeTabs(animated: false)
    }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        buttons.forEach { $0.needsDisplay = true }
        [addButton, overflowButton, sidebarButton].forEach { $0.needsDisplay = true }
        needsLayout = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        AppTheme.divider.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    override var isFlipped: Bool { false }

    func update(items newItems: [TabItem], selected newSelected: Int) {
        guard newItems != items || newSelected != selected else { return }
        let selectionChanged = newSelected != selected || newItems.count != items.count
        items = newItems
        selected = newSelected
        while buttons.count < items.count { addButtonForTab() }
        while buttons.count > items.count { buttons.removeLast().removeFromSuperview() }
        for (index, item) in items.enumerated() {
            buttons[index].configure(item: item, selected: index == selected)
        }
        if selectionChanged { revealSelected = true }
        needsLayout = true
    }

    private var revealSelected = true

    private func addButtonForTab() {
        let button = TabButton()
        let withIndex = { [weak self, weak button] (action: (TabBarView, Int) -> Void) in
            guard let self, let button, let index = self.buttons.firstIndex(of: button) else { return }
            action(self, index)
        }
        button.onSelect = { withIndex { $0.onSelect?($1) } }
        button.onClose = { withIndex { $0.onClose?($1) } }
        button.onKeepOpen = { withIndex { $0.onAction?(.keepOpen, $1) } }
        button.menuProvider = {
            var menu: NSMenu?
            withIndex { menu = $0.contextMenu(forTabAt: $1) }
            return menu
        }
        button.onDrag = { [weak self, weak button] phase, x in
            guard let self, let button else { return }
            self.drag(button, phase: phase, x: x)
        }
        strip.addSubview(button)
        buttons.append(button)
    }

    private func stripLayout() -> TabStripLayout {
        let fixed = 2 * (Layout.buttonSize + Layout.spacing)
        let available = bounds.width - leadingInset - Layout.trailingInset - fixed
        let plain = stripLayout(width: available)
        return plain.overflows ? stripLayout(width: available - Layout.buttonSize - Layout.spacing) : plain
    }

    private func stripLayout(width: CGFloat) -> TabStripLayout {
        TabStripLayout(
            count: items.count, visibleWidth: Double(width), minimum: Double(Layout.minimumTabWidth),
            maximum: Double(Layout.maximumTabWidth), spacing: Double(Layout.spacing))
    }

    override func layout() {
        super.layout()
        let layout = stripLayout()
        let visible = CGFloat(layout.visibleWidth)
        strip.frame = NSRect(x: leadingInset, y: 0, width: max(visible, 0), height: bounds.height)
        if revealSelected {
            offset = CGFloat(layout.offset(revealing: selected, from: Double(offset)))
            revealSelected = false
        } else {
            offset = CGFloat(layout.clamped(Double(offset)))
        }
        placeTabs(animated: false)
        let buttonY = (bounds.height - Layout.buttonSize) / 2
        let tabsEnd = leadingInset + min(CGFloat(layout.contentWidth), visible)
        var x = tabsEnd + (items.isEmpty ? 0 : Layout.spacing)
        overflowButton.isHidden = !layout.overflows
        if layout.overflows {
            overflowButton.frame = NSRect(x: x, y: buttonY, width: Layout.buttonSize, height: Layout.buttonSize)
            x += Layout.buttonSize + Layout.spacing
        }
        addButton.frame = NSRect(x: x, y: buttonY, width: Layout.buttonSize, height: Layout.buttonSize)
        sidebarButton.frame = NSRect(
            x: bounds.width - Layout.trailingInset - Layout.buttonSize, y: buttonY, width: Layout.buttonSize,
            height: Layout.buttonSize)
    }

    private func placeTabs(animated: Bool) {
        let layout = stripLayout()
        let y = (bounds.height - Layout.tabHeight) / 2
        let width = CGFloat(layout.tabWidth)
        for (index, button) in buttons.enumerated() where dragging?.button !== button {
            let frame = NSRect(
                x: CGFloat(index) * CGFloat(layout.stride) - offset, y: y, width: width, height: Layout.tabHeight)
            if animated { button.animator().frame = frame } else { button.frame = frame }
        }
    }

    private func animateTabs() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Layout.animation
            placeTabs(animated: true)
        }
    }

    private func showAllTabs() {
        let menu = NSMenu()
        for (index, item) in items.enumerated() {
            let entry = menu.add(item.label.title) { [weak self] in self?.onSelect?(index) }
            entry.state = index == selected ? .on : .off
            entry.image = NSImage(systemSymbolName: item.label.symbol, accessibilityDescription: nil)
            entry.toolTip = item.label.detail.isEmpty ? nil : item.label.detail
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: overflowButton.bounds.height + 2), in: overflowButton)
    }

    func contextMenu(forTabAt index: Int) -> NSMenu {
        let menu = NSMenu()
        for action in TabAction.allCases where action.isAvailable(at: index, in: items) {
            if action == .close { menu.addItem(.separator()) }
            menu.add(action.title) { [weak self] in self?.onAction?(action, index) }
        }
        return menu
    }

    private func drag(_ button: TabButton, phase: TabButton.DragPhase, x: CGFloat) {
        switch phase {
        case .began:
            dragging = (button, x - button.frame.minX)
            button.layer?.zPosition = 1
        case .moved:
            guard let dragging else { return }
            let layout = stripLayout()
            let maxX = CGFloat(layout.stride) * CGFloat(buttons.count - 1) - offset
            button.frame.origin.x = min(max(x - dragging.offset, -offset), maxX)
            guard let from = buttons.firstIndex(of: button) else { return }
            let to = layout.index(atContentX: Double(button.frame.midX + offset))
            guard to != from else { return }
            buttons.remove(at: from)
            buttons.insert(button, at: to)
            let moved = items.remove(at: from)
            items.insert(moved, at: to)
            animateTabs()
            onMove?(from, to)
        case .ended:
            dragging = nil
            button.layer?.zPosition = 0
            animateTabs()
        }
    }
}

final class TabStripView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { true }
}
