import AppKit

final class CoreBarsView: NSView {
    private enum Layout {
        static let spacing: CGFloat = 3
        static let radius: CGFloat = 2
        static let minimumBarHeight: CGFloat = 1
        static let groupGap: CGFloat = 6
    }

    var values: [Double] = [] {
        didSet { needsDisplay = true }
    }
    var groupStarts: Set<Int> = [] {
        didSet { needsDisplay = true }
    }
    var barColor: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }
    var trackColor: NSColor = .quaternaryLabelColor {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty else { return }
        let count = CGFloat(values.count)
        let gaps = CGFloat(groupStarts.filter { $0 > 0 && $0 < values.count }.count) * Layout.groupGap
        let width = max(1, (bounds.width - Layout.spacing * (count - 1) - gaps) / count)
        var x = bounds.minX
        for (index, value) in values.enumerated() {
            if index > 0 { x += width + Layout.spacing + (groupStarts.contains(index) ? Layout.groupGap : 0) }
            let column = NSRect(x: x, y: bounds.minY, width: width, height: bounds.height)
            trackColor.setFill()
            NSBezierPath(roundedRect: column, xRadius: Layout.radius, yRadius: Layout.radius).fill()
            let fraction = value.isFinite ? min(max(value, 0), 1) : 0
            let height = max(Layout.minimumBarHeight, bounds.height * CGFloat(fraction))
            barColor.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x, y: bounds.minY, width: width, height: height), xRadius: Layout.radius,
                yRadius: Layout.radius
            ).fill()
        }
    }
}
