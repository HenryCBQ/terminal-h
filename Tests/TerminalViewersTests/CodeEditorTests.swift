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

    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString) ?? .standard
    }

    @Test func multipleCursorsTypeDeleteAndUndoAsOneEdit() throws {
        let editor = CodeEditor(language: .plain, theme: theme, isEditable: true, defaults: isolatedDefaults())
        editor.setText("uno\ndos\ntres", preservingScroll: false)
        let view = editor.textView
        let undo = try #require(view.undoManager)
        undo.groupsByEvent = false
        view.setCursors([TextCursor(at: 0), TextCursor(at: 4), TextCursor(at: 8)])
        #expect(view.hasMultipleCursors)
        undo.beginUndoGrouping()
        view.insertText("- ", replacementRange: NSRange(location: NSNotFound, length: 0))
        undo.endUndoGrouping()
        #expect(editor.text == "- uno\n- dos\n- tres")
        undo.beginUndoGrouping()
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        undo.endUndoGrouping()
        #expect(editor.text == "-uno\n-dos\n-tres")
        #expect(editor.lineStarts == LineStarts(editor.text as NSString))
        undo.undo()
        #expect(editor.text == "- uno\n- dos\n- tres")
        view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(!view.hasMultipleCursors)
    }

    @Test func selectingNextOccurrenceAddsCursors() {
        let editor = CodeEditor(language: .plain, theme: theme, isEditable: true, defaults: isolatedDefaults())
        editor.setText("foo bar foo baz foo", preservingScroll: false)
        let view = editor.textView
        view.setSelectedRange(NSRange(location: 1, length: 0))
        view.selectNextOccurrence()
        #expect(view.selectedRange() == NSRange(location: 0, length: 3))
        view.selectNextOccurrence()
        view.selectNextOccurrence()
        #expect(view.cursors.map(\.range).map(\.location) == [0, 8, 16])
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.text == "x bar x baz x")
    }

    @Test func deletingLinesWorksWithOneCursor() {
        let editor = CodeEditor(language: .plain, theme: theme, isEditable: true, defaults: isolatedDefaults())
        editor.setText("uno\ndos\ntres", preservingScroll: false)
        editor.textView.setSelectedRange(NSRange(location: 5, length: 0))
        editor.textView.deleteLines()
        #expect(editor.text == "uno\ntres")
    }

    @Test func wrappingIsOnByDefaultAndToggles() {
        let defaults = isolatedDefaults()
        let editor = CodeEditor(language: .plain, theme: theme, isEditable: true, defaults: defaults)
        #expect(editor.wrapsLines)
        #expect(editor.textView.textContainer?.widthTracksTextView == true)
        #expect(!editor.scrollView.hasHorizontalScroller)
        editor.toggleWrapping()
        #expect(!editor.wrapsLines)
        #expect(defaults.bool(forKey: CodeEditor.wrapsLinesKey) == false)
        #expect(editor.textView.textContainer?.widthTracksTextView == false)
        #expect(editor.scrollView.hasHorizontalScroller)
    }
}
