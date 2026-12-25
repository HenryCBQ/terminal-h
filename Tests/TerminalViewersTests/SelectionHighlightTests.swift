import AppKit
import InterfaceKit
import TerminalCore
import Testing

@testable import TerminalViewers

@MainActor
struct SelectionHighlightTests {
    private func background(_ view: NSTextView) -> NSColor? {
        view.selectedTextAttributes[.backgroundColor] as? NSColor
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 5_000_000) }
    }

    @Test func editorsAndPreviewsUseTheTextSelectionColour() {
        let theme = ViewerTheme(palette: .ocean, font: .systemFont(ofSize: 13))
        let editor = CodeEditor(language: .swift, theme: theme, isEditable: true)
        let preview = MarkdownPreview(theme: theme, documentURL: nil)
        #expect(background(editor.textView) == NSColor(ThemePalette.ocean.textSelection))
        #expect(background(preview.textView) == NSColor(ThemePalette.ocean.textSelection))
    }

    @Test func copyingBlinksTwiceAndSettles() async throws {
        let blink = CopyBlink()
        var states: [Bool] = []
        blink.onChange = { states.append(blink.isLit) }
        blink.start()
        #expect(states == [true])
        try await waitUntil { states.count == CopyBlink.phaseCount }
        #expect(states == [true, false, true, false])
    }

    @Test func aSecondCopyRestartsTheBlink() async throws {
        let blink = CopyBlink()
        var changes = 0
        blink.onChange = { changes += 1 }
        blink.start()
        blink.start()
        try await waitUntil { changes == CopyBlink.phaseCount + 1 }
        try await Task.sleep(nanoseconds: UInt64(CopyBlink.phaseDuration * 2 * 1_000_000_000))
        #expect(changes == CopyBlink.phaseCount + 1)
        #expect(!blink.isLit)
    }

    @Test func aThemeChangeDuringTheBlinkEndsInTheNewColour() async throws {
        let view = NSTextView(frame: .zero)
        let highlight = SelectionHighlight(view)
        highlight.palette = .midnight
        highlight.blinkCopied()
        #expect(background(view) == NSColor(ThemePalette.midnight.accent))
        highlight.palette = .paper
        try await waitUntil { background(view) == NSColor(ThemePalette.paper.textSelection) }
        try await Task.sleep(nanoseconds: UInt64(CopyBlink.phaseDuration * 4 * 1_000_000_000))
        #expect(background(view) == NSColor(ThemePalette.paper.textSelection))
    }
}
