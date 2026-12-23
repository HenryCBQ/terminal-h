import AppKit
import TerminalCore

extension NSAttributedString.Key {
    static let markdownCodeBlock = NSAttributedString.Key("terminalh.markdown.codeBlock")
    static let markdownQuote = NSAttributedString.Key("terminalh.markdown.quote")
    static let markdownTask = NSAttributedString.Key("terminalh.markdown.task")
    static let markdownAnchor = NSAttributedString.Key("terminalh.markdown.anchor")
    static let markdownRule = NSAttributedString.Key("terminalh.markdown.rule")
}

struct MarkdownStyle {
    static let headingScales: [CGFloat] = [1.7, 1.4, 1.2, 1.05, 1.0, 0.95]
    static let referenceBodySize: CGFloat = 14
    static let referenceEditorSize: CGFloat = 15
    static let codeScale: CGFloat = 0.9
    static let lineHeightMultiple: CGFloat = 1.22
    var listIndent: CGFloat { 24 * scale }
    var quoteIndent: CGFloat { 18 * scale }
    var codePadding: CGFloat { 14 * scale }
    var blockSpacing: CGFloat { 10 * scale }
    var headingSpacingBefore: CGFloat { 18 * scale }
    var headingSpacingAfter: CGFloat { 6 * scale }
    static let bullets = ["•", "◦", "▪"]
    static let uncheckedBox = "☐"
    static let checkedBox = "☑"
    var cellPadding: CGFloat { 6 * scale }
    static let cellBorder: CGFloat = 1
    static let cellLineHeightMultiple: CGFloat = 1.12
    var compactTableWidth: Double { 360 * Double(scale) }
    var characterWidth: Double { MarkdownTableLayout.averageCharacterWidth * Double(scale) }
    static let maximumImageSize = NSSize(width: 1200, height: 900)
    static let maximumImageBytes = 4_000_000
    static let imageBackingScale: CGFloat = 2
    static let maximumImagePixelSize = Int(max(maximumImageSize.width, maximumImageSize.height) * imageBackingScale)

    let scale: CGFloat
    let bodySize: CGFloat
    let bodyFont: NSFont
    let codeFont: NSFont
    let text: NSColor
    let muted: NSColor
    let link: NSColor
    let codeBackground: NSColor
    let tableBorder: NSColor
    let tableHeaderFill: NSColor
    let tokenColor: (TokenKind) -> NSColor

    init(theme: ViewerTheme) {
        scale = theme.font.pointSize / Self.referenceEditorSize
        bodySize = Self.referenceBodySize * scale
        bodyFont = .systemFont(ofSize: bodySize)
        let codeSize = bodySize * Self.codeScale
        codeFont =
            NSFont(descriptor: theme.font.fontDescriptor, size: codeSize)
            ?? .monospacedSystemFont(ofSize: codeSize, weight: .regular)
        text = theme.foreground
        muted = theme.muted
        link = theme.accent
        codeBackground = theme.subtleFill
        tableBorder = theme.divider
        tableHeaderFill = theme.chrome
        tokenColor = { theme.color(for: $0) }
    }

    func headingFont(level: Int) -> NSFont {
        let headingScale = Self.headingScales[min(max(level, 1), Self.headingScales.count) - 1]
        return .systemFont(ofSize: bodySize * headingScale, weight: level <= 3 ? .bold : .semibold)
    }
}
