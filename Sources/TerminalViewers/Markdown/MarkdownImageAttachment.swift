import AppKit

final class MarkdownImageAttachment: NSTextAttachment {
    private let naturalSize: NSSize

    init(image: NSImage, size: NSSize) {
        naturalSize = size
        super.init(data: nil, ofType: nil)
        self.image = image
        bounds = NSRect(origin: .zero, size: size)
    }

    required init?(coder: NSCoder) { nil }

    override func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        Self.fitted(naturalSize, width: lineFrag.width - position.x)
    }

    static func fitted(_ size: NSSize, width: CGFloat) -> NSRect {
        guard width > 0, size.width > width else { return NSRect(origin: .zero, size: size) }
        return NSRect(x: 0, y: 0, width: width, height: size.height * width / size.width)
    }
}
