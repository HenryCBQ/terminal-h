import AppKit
import TerminalCore

enum TabStatus: Equatable {
    case idle
    case running
    case failed
}

struct TabItem: Equatable {
    let id: ObjectIdentifier
    let label: TabLabel
    let status: TabStatus
    var isPreview = false
}

enum TabAction: Int, CaseIterable {
    case duplicate
    case keepOpen
    case close
    case closeOthers
    case closeToTheRight

    var title: String {
        switch self {
        case .duplicate: return AppCommand.duplicateTab.title
        case .keepOpen: return "Mantener abierta"
        case .close: return AppCommand.closeTab.title
        case .closeOthers: return "Cerrar las demás"
        case .closeToTheRight: return "Cerrar las de la derecha"
        }
    }

    func isAvailable(at index: Int, in items: [TabItem]) -> Bool {
        switch self {
        case .duplicate, .close: return true
        case .keepOpen: return items[index].isPreview
        case .closeOthers: return items.count > 1
        case .closeToTheRight: return index < items.count - 1
        }
    }
}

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
        while buttons.count < items.count {
            let button = TabButton()
            button.onSelect = { [weak self, weak button] in
                guard let self, let button, let index = self.buttons.firstIndex(of: button) else { return }
                self.onSelect?(index)
            }
            button.onClose = { [weak self, weak button] in
                guard let self, let button, let index = self.buttons.firstIndex(of: button) else { return }
                self.onClose?(index)
            }
            button.onKeepOpen = { [weak self, weak button] in
                guard let self, let button, let index = self.buttons.firstIndex(of: button) else { return }
                self.onAction?(.keepOpen, index)
            }
            button.menuProvider = { [weak self, weak button] in
                guard let self, let button, let index = self.buttons.firstIndex(of: button) else { return nil }
                return self.contextMenu(forTabAt: index)
            }
            button.onDrag = { [weak self, weak button] phase, x in
                guard let self, let button else { return }
                self.drag(button, phase: phase, x: x)
            }
            strip.addSubview(button)
            buttons.append(button)
        }
        while buttons.count > items.count { buttons.removeLast().removeFromSuperview() }
        for (index, item) in items.enumerated() {
            buttons[index].configure(item: item, selected: index == selected)
        }
        if selectionChanged { revealSelected = true }
        needsLayout = true
    }

    private var revealSelected = true

    private func stripLayout(reservingOverflow: Bool? = nil) -> TabStripLayout {
        let fixed = 2 * (Layout.buttonSize + Layout.spacing)
        let base = bounds.width - leadingInset - Layout.trailingInset - fixed
        let plain = TabStripLayout(
            count: items.count, visibleWidth: Double(base), minimum: Double(Layout.minimumTabWidth),
            maximum: Double(Layout.maximumTabWidth), spacing: Double(Layout.spacing))
        guard reservingOverflow ?? plain.overflows else { return plain }
        return TabStripLayout(
            count: items.count, visibleWidth: Double(base - Layout.buttonSize - Layout.spacing),
            minimum: Double(Layout.minimumTabWidth), maximum: Double(Layout.maximumTabWidth),
            spacing: Double(Layout.spacing))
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

    private func showAllTabs() {
        let menu = NSMenu()
        for (index, item) in items.enumerated() {
            let entry = NSMenuItem(title: item.label.title, action: #selector(chooseTab(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.state = index == selected ? .on : .off
            entry.image = NSImage(systemSymbolName: item.label.symbol, accessibilityDescription: nil)
            entry.toolTip = item.label.detail.isEmpty ? nil : item.label.detail
            menu.addItem(entry)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: overflowButton.bounds.height + 2), in: overflowButton)
    }

    func contextMenu(forTabAt index: Int) -> NSMenu {
        let menu = NSMenu()
        for action in TabAction.allCases where action.isAvailable(at: index, in: items) {
            if action == .close { menu.addItem(.separator()) }
            let entry = NSMenuItem(title: action.title, action: #selector(performTabAction(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.representedObject = action
            menu.addItem(entry)
        }
        return menu
    }

    @objc private func performTabAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? TabAction else { return }
        onAction?(action, sender.tag)
    }

    @objc private func chooseTab(_ sender: NSMenuItem) {
        onSelect?(sender.tag)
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
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Layout.animation
                placeTabs(animated: true)
            }
            onMove?(from, to)
        case .ended:
            dragging = nil
            button.layer?.zPosition = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Layout.animation
                placeTabs(animated: true)
            }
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

final class TabButton: NSView {
    private static let middleButton = 2
    enum DragPhase {
        case began
        case moved
        case ended
    }

    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onKeepOpen: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    var onDrag: ((DragPhase, CGFloat) -> Void)?

    private var item: TabItem?
    private var isSelected = false
    private var hovering = false
    private var hoveringClose = false
    private var pressLocation: CGFloat?
    private var isDragging = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { false }

    func configure(item: TabItem, selected: Bool) {
        guard item != self.item || selected != isSelected else { return }
        self.item = item
        isSelected = selected
        toolTip = item.label.detail.isEmpty ? item.label.title : item.label.detail
        needsDisplay = true
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }

    override func accessibilityLabel() -> String? { item?.label.title }

    override func accessibilityHelp() -> String? { item?.label.detail }

    override func accessibilityValue() -> Any? { isSelected }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        hoveringClose = false
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let over = closeRect.insetBy(dx: -3, dy: -3).contains(convert(event.locationInWindow, from: nil))
        if over != hoveringClose {
            hoveringClose = over
            needsDisplay = true
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if showsClose, closeRect.insetBy(dx: -3, dy: -3).contains(point) {
            onClose?()
            return
        }
        pressLocation = superview?.convert(event.locationInWindow, from: nil).x
        isDragging = false
        if event.clickCount == 2, item?.isPreview == true { onKeepOpen?() }
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview, let pressLocation else { return }
        let x = superview.convert(event.locationInWindow, from: nil).x
        if !isDragging {
            guard abs(x - pressLocation) > 4 else { return }
            isDragging = true
            onDrag?(.began, pressLocation)
        }
        onDrag?(.moved, x)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging, let superview { onDrag?(.ended, superview.convert(event.locationInWindow, from: nil).x) }
        isDragging = false
        pressLocation = nil
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == Self.middleButton { onClose?() }
    }

    private var showsClose: Bool { hovering }

    private var titleFont: NSFont {
        let font = AppTheme.font(12, weight: isSelected ? .semibold : .medium)
        return item?.isPreview == true ? NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) : font
    }

    private var closeRect: NSRect {
        let side = AppTheme.size(15)
        return NSRect(
            x: bounds.maxX - side - AppTheme.size(5), y: (bounds.height - side) / 2, width: side, height: side)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
        if isSelected {
            AppTheme.background.setFill()
            shape.fill()
            AppTheme.divider.setStroke()
            shape.lineWidth = 1
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7).stroke()
        } else if hovering {
            AppTheme.foreground.withAlphaComponent(0.06).setFill()
            shape.fill()
        }
        let textColor = isSelected ? AppTheme.foreground : AppTheme.muted
        var x: CGFloat = 10
        if let image = NSImage(systemSymbolName: item.label.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: AppTheme.size(13), weight: .medium))
        {
            let tinted = image.tinted(isSelected ? AppTheme.accent : AppTheme.muted)
            let size = tinted.size
            tinted.draw(in: NSRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
            x += size.width + 7
        }
        let trailing: CGFloat = AppTheme.size(showsClose ? 26 : (item.status == .idle ? 9 : 20))
        let title = NSAttributedString(
            string: item.label.title,
            attributes: [
                .font: titleFont,
                .foregroundColor: textColor,
                .paragraphStyle: Self.truncating,
            ])
        let titleHeight = title.size().height
        title.draw(
            in: NSRect(
                x: x, y: (bounds.height - titleHeight) / 2 - 0.5, width: max(bounds.width - x - trailing, 0),
                height: titleHeight))
        if showsClose {
            if hoveringClose {
                AppTheme.foreground.withAlphaComponent(0.12).setFill()
                NSBezierPath(roundedRect: closeRect, xRadius: 4, yRadius: 4).fill()
            }
            if let close = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Cerrar pestaña")?
                .withSymbolConfiguration(.init(pointSize: AppTheme.size(10), weight: .bold))
            {
                let tinted = close.tinted(AppTheme.muted)
                let size = tinted.size
                tinted.draw(
                    in: NSRect(
                        x: closeRect.midX - size.width / 2, y: closeRect.midY - size.height / 2, width: size.width,
                        height: size.height))
            }
        } else if item.status != .idle {
            let color = item.status == .failed ? AppTheme.danger : AppTheme.accent
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 15, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
    }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()
}

final class SymbolButton: NSView {
    var onClick: (() -> Void)?
    private let symbol: String
    private var hovering = false

    init(symbol: String, help: String) {
        self.symbol = symbol
        super.init(frame: .zero)
        toolTip = help
        setAccessibilityRole(.button)
        setAccessibilityLabel(help)
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            AppTheme.foreground.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        guard
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
                .withSymbolConfiguration(.init(pointSize: AppTheme.size(14), weight: .medium))
        else { return }
        let tinted = image.tinted(hovering ? AppTheme.foreground : AppTheme.muted)
        let size = tinted.size
        tinted.draw(
            in: NSRect(
                x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width,
                height: size.height))
    }
}

extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        return image
    }
}
