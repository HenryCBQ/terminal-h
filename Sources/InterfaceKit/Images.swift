import AppKit

extension NSImage {
    public static func symbol(
        _ name: String, pointSize: CGFloat, weight: NSFont.Weight = .medium, description: String? = nil
    ) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight))
    }

    public func tinted(_ color: NSColor) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        return image
    }

    public func draw(centeredIn rect: NSRect) {
        draw(
            in: NSRect(
                x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
    }

    public func draw(atX x: CGFloat, centeredIn bounds: NSRect) {
        draw(in: NSRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
    }
}
