import AppKit
import TerminalCore

extension NSColor {
    public convenience init(_ color: HexColor, alpha: CGFloat = 1) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}

extension CGColor {
    public static func make(_ color: HexColor, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}
