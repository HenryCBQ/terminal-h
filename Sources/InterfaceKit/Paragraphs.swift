import AppKit

extension NSParagraphStyle {
    public static let truncatingTail = truncating(.byTruncatingTail)
    public static let truncatingMiddle = truncating(.byTruncatingMiddle)

    private static func truncating(_ mode: NSLineBreakMode) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = mode
        return style
    }
}
