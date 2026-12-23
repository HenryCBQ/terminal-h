import AppKit
import InterfaceKit
import TerminalCore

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
        trackPointer([.mouseMoved, .activeAlways])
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
        return item?.isPreview == true ? font.italic : font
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
        if let image = NSImage.symbol(item.label.symbol, pointSize: AppTheme.size(13)) {
            image.tinted(isSelected ? AppTheme.accent : AppTheme.muted).draw(atX: x, centeredIn: bounds)
            x += image.size.width + 7
        }
        let trailing: CGFloat = AppTheme.size(showsClose ? 26 : (item.status == .idle ? 9 : 20))
        let title = NSAttributedString(
            string: item.label.title,
            attributes: [
                .font: titleFont,
                .foregroundColor: textColor,
                .paragraphStyle: NSParagraphStyle.truncatingTail,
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
            NSImage.symbol("xmark", pointSize: AppTheme.size(10), weight: .bold)?
                .tinted(AppTheme.muted).draw(centeredIn: closeRect)
        } else if item.status != .idle {
            let color = item.status == .failed ? AppTheme.danger : AppTheme.accent
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 15, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
    }

}
