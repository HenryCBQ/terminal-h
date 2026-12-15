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
    static let bodySize: CGFloat = 14
    static let codeScale: CGFloat = 0.9
    static let lineHeightMultiple: CGFloat = 1.22
    static let listIndent: CGFloat = 24
    static let quoteIndent: CGFloat = 18
    static let codePadding: CGFloat = 14
    static let blockSpacing: CGFloat = 10
    static let headingSpacingBefore: CGFloat = 18
    static let headingSpacingAfter: CGFloat = 6
    static let bullets = ["•", "◦", "▪"]
    static let uncheckedBox = "☐"
    static let checkedBox = "☑"
    static let cellPadding: CGFloat = 6
    static let cellBorder: CGFloat = 1
    static let cellLineHeightMultiple: CGFloat = 1.12
    static let compactTableWidth = 360.0
    static let maximumImageSize = NSSize(width: 760, height: 560)
    static let maximumImageBytes = 4_000_000
    static let imageBackingScale: CGFloat = 2
    static let maximumImagePixelSize = Int(max(maximumImageSize.width, maximumImageSize.height) * imageBackingScale)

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
        bodyFont = .systemFont(ofSize: Self.bodySize)
        let codeSize = Self.bodySize * Self.codeScale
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
        let scale = Self.headingScales[min(max(level, 1), Self.headingScales.count) - 1]
        return .systemFont(ofSize: Self.bodySize * scale, weight: level <= 3 ? .bold : .semibold)
    }
}
