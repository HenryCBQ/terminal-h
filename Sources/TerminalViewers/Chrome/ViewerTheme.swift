import AppKit
import InterfaceKit
import TerminalCore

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
        background = NSColor(palette.background)
        foreground = NSColor(palette.foreground)
        chrome = NSColor(palette.chrome)
        divider = NSColor(palette.divider)
        accent = NSColor(palette.accent)
        muted = NSColor(palette.muted)
        danger = NSColor(palette.danger)
        warning = NSColor(palette.warning)
        selection = NSColor(palette.selection)
        currentLine = NSColor(palette.foreground, alpha: palette.isLight ? 0.045 : 0.05)
        subtleFill = NSColor(palette.foreground, alpha: palette.isLight ? 0.06 : 0.08)
        var colors: [TokenKind: NSColor] = [:]
        for kind in Self.allKinds {
            colors[kind] = NSColor(palette.color(for: kind))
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
