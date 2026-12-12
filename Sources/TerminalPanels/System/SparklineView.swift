import AppKit

final class SparklineView: NSView {
    struct Series {
        var values: [Double]
        var color: NSColor
    }

    private enum Layout {
        static let lineWidth: CGFloat = 1.5
        static let fillAlpha: CGFloat = 0.24
        static let baselineAlpha: CGFloat = 0.5
    }

    var capacity = 60
    var series: [Series] = [] {
        didSet { needsDisplay = true }
    }
    var maximum: Double = 1 {
        didSet { needsDisplay = true }
    }
    var baselineColor: NSColor = .separatorColor {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0, dy: Layout.lineWidth)
        baselineColor.withAlphaComponent(Layout.baselineAlpha).setFill()
        NSRect(x: rect.minX, y: bounds.minY, width: rect.width, height: 1).fill()
        for item in series {
            let points = SparklineGeometry.points(
                for: item.values, capacity: capacity, maximum: maximum, in: rect)
            guard let first = points.first, let last = points.last else { continue }
            let line = NSBezierPath()
            line.move(to: first)
            points.dropFirst().forEach { line.line(to: $0) }
            let area = line.copy() as? NSBezierPath ?? NSBezierPath()
            area.line(to: NSPoint(x: last.x, y: bounds.minY))
            area.line(to: NSPoint(x: first.x, y: bounds.minY))
            area.close()
            item.color.withAlphaComponent(Layout.fillAlpha).setFill()
            area.fill()
            line.lineWidth = Layout.lineWidth
            line.lineJoinStyle = .round
            item.color.setStroke()
            line.stroke()
        }
    }
}
