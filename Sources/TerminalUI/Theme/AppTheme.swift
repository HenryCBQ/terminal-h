import AppKit
import TerminalCore

public enum AppTheme {
    public static let palette = ThemePalette.midnight

    static let background = NSColor(palette.background)
    static let foreground = NSColor(palette.foreground)
    static let selection = NSColor(palette.selection)
    static let divider = NSColor(palette.divider)
    static let accent = NSColor(palette.accent)
    static let muted = NSColor(palette.muted)
    static let danger = NSColor(palette.danger)
}

extension NSColor {
    convenience init(_ color: HexColor, alpha: CGFloat = 1) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}
