import AppKit
import InterfaceKit
import TerminalCore

struct CommandPainter {
    let font: NSFont
    let isKnownCommand: (String) -> Bool

    var baseAttributes: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: AppTheme.foreground] }

    func paint(_ storage: NSTextStorage) {
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
        for token in ShellCommandHighlighter.tokens(in: storage.string) {
            guard let range = Self.range(token.range, in: storage) else { continue }
            storage.addAttribute(.foregroundColor, value: SyntaxColors.color(for: token.kind), range: range)
        }
        let bold = font.bold
        for command in ShellCommandHighlighter.commandNames(in: storage.string) {
            guard let range = Self.range(command.range, in: storage) else { continue }
            let known = isKnownCommand(command.name)
            storage.addAttribute(.foregroundColor, value: known ? AppTheme.success : AppTheme.foreground, range: range)
            if known { storage.addAttribute(.font, value: bold, range: range) }
        }
    }

    private static func range(_ range: Range<Int>, in storage: NSTextStorage) -> NSRange? {
        range.upperBound <= storage.length ? NSRange(location: range.lowerBound, length: range.count) : nil
    }
}
