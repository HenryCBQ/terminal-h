import AppKit
import TerminalCore

extension NSColor {
    convenience init(hexColor: HexColor, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat(hexColor.red), green: CGFloat(hexColor.green), blue: CGFloat(hexColor.blue), alpha: alpha)
    }
}

struct ViewerTheme {
    private static let allKinds: [TokenKind] = [
        .keyword, .type, .string, .number, .comment, .function, .property, .constant, .variable, .operator, .tag,
        .attribute, .heading, .emphasis, .link, .key, .punctuation,
    ]

    let palette: ThemePalette
    let font: NSFont
    let background: NSColor
    let foreground: NSColor
    let chrome: NSColor
    let divider: NSColor
    let accent: NSColor
    let muted: NSColor
    let danger: NSColor
    let warning: NSColor
    let selection: NSColor
    let currentLine: NSColor
    let subtleFill: NSColor
    private let tokenColors: [TokenKind: NSColor]

    init(palette: ThemePalette, font: NSFont) {
        self.palette = palette
        self.font = font
        background = NSColor(hexColor: palette.background)
        foreground = NSColor(hexColor: palette.foreground)
        chrome = NSColor(hexColor: palette.chrome)
        divider = NSColor(hexColor: palette.divider)
        accent = NSColor(hexColor: palette.accent)
        muted = NSColor(hexColor: palette.muted)
        danger = NSColor(hexColor: palette.danger)
        warning = NSColor(hexColor: palette.warning)
        selection = NSColor(hexColor: palette.selection)
        currentLine = NSColor(hexColor: palette.foreground, alpha: palette.isLight ? 0.045 : 0.05)
        subtleFill = NSColor(hexColor: palette.foreground, alpha: palette.isLight ? 0.06 : 0.08)
        var colors: [TokenKind: NSColor] = [:]
        for kind in Self.allKinds {
            colors[kind] = NSColor(hexColor: palette.color(for: kind))
        }
        tokenColors = colors
    }

    var appearance: NSAppearance? {
        NSAppearance(named: palette.isLight ? .aqua : .darkAqua)
    }

    func color(for kind: TokenKind) -> NSColor {
        tokenColors[kind] ?? foreground
    }

    func with(font: NSFont) -> ViewerTheme {
        ViewerTheme(palette: palette, font: font)
    }

    func with(palette: ThemePalette) -> ViewerTheme {
        ViewerTheme(palette: palette, font: font)
    }
}
