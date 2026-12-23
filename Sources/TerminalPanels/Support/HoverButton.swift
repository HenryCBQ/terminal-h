import AppKit

final class HoverButton: NSButton {
    private enum Layout {
        static let hoverAlpha: CGFloat = 0.1
        static let pressedAlpha: CGFloat = 0.18
        static let radius: CGFloat = 6
    }

    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }

    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isHovered = false
    }

    override func draw(_ dirtyRect: NSRect) {
        if isEnabled, isHovered || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? Layout.pressedAlpha : Layout.hoverAlpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Layout.radius, yRadius: Layout.radius).fill()
        }
        super.draw(dirtyRect)
    }
}
