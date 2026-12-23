import AppKit
import InterfaceKit
import TerminalCore

enum SyntaxColors {
    static func color(for kind: TokenKind) -> NSColor { NSColor(AppTheme.palette.color(for: kind)) }
}
