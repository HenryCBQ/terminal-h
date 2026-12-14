import AppKit
import TerminalCore
import Testing

@testable import TerminalViewers

@MainActor
struct CodeEditorTests {
    private let theme = ViewerTheme(palette: .midnight, font: .monospacedSystemFont(ofSize: 13, weight: .regular))

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func expectedColors(_ editor: CodeEditor) -> [NSColor] {
        let text = editor.text
        let runs = SyntaxRuns(
            tokens: SyntaxHighlighter.tokens(in: text, language: .swift), length: (text as NSString).length)
        var colors: [NSColor] = []
        for run in runs.runs {
            let color = run.kind.map { theme.color(for: $0) } ?? theme.foreground
            colors += Array(repeating: color, count: run.end - run.start)
        }
        return colors
    }

    private func actualColors(_ editor: CodeEditor) -> [NSColor] {
        guard let storage = editor.textView.textStorage else { return [] }
        return (0..<storage.length).map {
            storage.attribute(.foregroundColor, at: $0, effectiveRange: nil) as? NSColor ?? .clear
        }
    }

    @Test func incrementalRecolouringMatchesAFullPass() async throws {
        let editor = CodeEditor(language: .swift, theme: theme, isEditable: true)
        editor.setText("let a = 1\n/* nota\nfin */\nfunc b() {}\n", preservingScroll: false)
        try await waitUntil { actualColors(editor) == expectedColors(editor) }
        #expect(actualColors(editor) == expectedColors(editor))
        let edits: [(NSRange, String)] = [
            (NSRange(location: 0, length: 0), "var s = \"texto\"\n"),
            (NSRange(location: 20, length: 3), ""),
            (NSRange(location: 5, length: 0), "/*"),
            (NSRange(location: 5, length: 2), ""),
        ]
        for (range, replacement) in edits {
            editor.textView.insertText(replacement, replacementRange: range)
            try await waitUntil { actualColors(editor) == expectedColors(editor) }
            #expect(actualColors(editor) == expectedColors(editor))
        }
        #expect(editor.text.hasPrefix("var s = \"texto\"\nlet  1\n"))
    }
}
