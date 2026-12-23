import AppKit

final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let documentFrame = documentView.frame
        if documentFrame.width < rect.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        }
        if documentFrame.height < rect.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        }
        return rect
    }
}

final class CheckerboardView: NSView {
    enum Layout {
        static let square: CGFloat = 8
    }

    var light: NSColor = .white
    var dark: NSColor = .lightGray

    override var isFlipped: Bool { true }

    override func draw(_ rect: NSRect) {
        let dirtyRect = rect.intersection(bounds)
        light.setFill()
        dirtyRect.fill()
        dark.setFill()
        let size = Layout.square
        let firstRow = Int(dirtyRect.minY / size)
        let lastRow = Int(dirtyRect.maxY / size)
        let firstColumn = Int(dirtyRect.minX / size)
        let lastColumn = Int(dirtyRect.maxX / size)
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn where (row + column) % 2 == 1 {
                NSRect(x: CGFloat(column) * size, y: CGFloat(row) * size, width: size, height: size)
                    .intersection(bounds).fill()
            }
        }
    }
}

final class FocusableScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { true }
}
