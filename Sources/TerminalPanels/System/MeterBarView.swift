import AppKit

final class MeterBarView: NSView {
    struct Segment {
        var fraction: Double
        var color: NSColor
    }

    var segments: [Segment] = [] {
        didSet { needsDisplay = true }
    }
    var trackColor: NSColor = .quaternaryLabelColor {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        trackColor.setFill()
        track.fill()
        NSGraphicsContext.saveGraphicsState()
        track.addClip()
        var x = bounds.minX
        for segment in segments {
            let fraction = segment.fraction.isFinite ? min(max(segment.fraction, 0), 1) : 0
            let width = min(bounds.width * CGFloat(fraction), bounds.maxX - x)
            guard width > 0 else { continue }
            segment.color.setFill()
            NSRect(x: x, y: bounds.minY, width: width, height: bounds.height).fill()
            x += width
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
