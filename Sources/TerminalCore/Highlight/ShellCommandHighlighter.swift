import Foundation

public enum ShellCommandHighlighter {
    public static func tokens(in command: String) -> [SyntaxToken] {
        ShellScanner.scan(Array(command.utf16)).tokens
    }

    public static func commandNames(in command: String) -> [(name: String, range: Range<Int>)] {
        let units = Array(command.utf16)
        return ShellScanner.scan(units).commands.map { range in
            (name: String(decoding: units[range], as: UTF16.self), range: range)
        }
    }
}
