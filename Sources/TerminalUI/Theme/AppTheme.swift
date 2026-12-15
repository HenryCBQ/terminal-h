import AppKit
import TerminalCore

public enum AppTheme {
    public static let didChange = Notification.Name("terminal-h.theme.didChange")

    public private(set) static var palette = ThemePalette.midnight
    public private(set) static var scale: CGFloat = 1

    static let baseScale: CGFloat = 1.1
    static let referenceFontSize: CGFloat = 14
    static let sidebarBaseScale: CGFloat = 1.05
    static let sidebarZoomFollow: CGFloat = 0.6

    static var sidebarScale: CGFloat { sidebarBaseScale * (1 + (scale - 1) * sidebarZoomFollow) }

    public static func setScale(fontSize: Double) {
        let newScale = max(CGFloat(fontSize) / referenceFontSize, 0.7)
        guard abs(newScale - scale) > 0.001 else { return }
        scale = newScale
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func zoomed(_ points: CGFloat) -> CGFloat { (points * scale * 2).rounded() / 2 }

    static func size(_ points: CGFloat) -> CGFloat { (points * baseScale * scale * 2).rounded() / 2 }

    static func font(_ points: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size(points), weight: weight)
    }

    public static func apply(_ newPalette: ThemePalette) {
        guard newPalette != palette else { return }
        palette = newPalette
        NSApp.appearance = appearance
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static var appearance: NSAppearance? { NSAppearance(named: palette.isLight ? .aqua : .darkAqua) }
    static var background: NSColor { NSColor(palette.background) }

    static func color(for prompt: PromptColor) -> NSColor {
        switch prompt {
        case .rgb(let hex):
            return NSColor(HexColor(hex))
        case .indexed(let index) where index >= 0 && index < palette.ansi.count:
            return NSColor(palette.ansi[index])
        case .indexed(let index) where (16..<232).contains(index):
            let cube = index - 16
            let level: (Int) -> UInt32 = { $0 == 0 ? 0 : UInt32(55 + $0 * 40) }
            return NSColor(HexColor(level(cube / 36) << 16 | level(cube / 6 % 6) << 8 | level(cube % 6)))
        case .indexed(let index) where (232..<256).contains(index):
            let gray = UInt32(8 + (index - 232) * 10)
            return NSColor(HexColor(gray << 16 | gray << 8 | gray))
        case .indexed:
            return foreground
        }
    }
    static var chrome: NSColor { NSColor(palette.chrome) }
    static var foreground: NSColor { NSColor(palette.foreground) }
    static var selection: NSColor { NSColor(palette.selection) }
    static var divider: NSColor { NSColor(palette.divider) }
    static var accent: NSColor { NSColor(palette.accent) }
    static var muted: NSColor { NSColor(palette.muted) }
    static var danger: NSColor { NSColor(palette.danger) }
    static var success: NSColor { NSColor(palette.success) }
}

extension NSColor {
    convenience init(_ color: HexColor, alpha: CGFloat = 1) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}
