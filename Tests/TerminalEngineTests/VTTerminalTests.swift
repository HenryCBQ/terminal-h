import Foundation
import Testing
import TerminalCore
@testable import TerminalEngine

struct VTTerminalTests {
    private func makeTerminal(columns: UInt16 = 20, rows: UInt16 = 4) throws -> VTTerminal {
        try #require(
            VTTerminal(
                columns: columns, rows: rows, scrollbackLines: 100, palette: .midnight, cursorStyle: .bar,
                cursorBlink: true))
    }

    private func feed(_ terminal: VTTerminal, _ text: String) {
        Array(text.utf8).withUnsafeBytes { terminal.feed($0) }
    }

    private func read(_ terminal: VTTerminal) throws -> (VTFrame, VTDirtyRows) {
        let reader = try #require(VTFrameReader())
        var frame = VTFrame()
        let dirty = reader.update(from: terminal, into: &frame)
        return (frame, dirty)
    }

    private func text(of row: [VTCell]) -> String {
        row.filter { !$0.attributes.contains(.spacer) }.map { $0.text.isEmpty ? " " : $0.text }.joined()
            .trimmingCharacters(in: .whitespaces)
    }

    @Test func plainTextAndAccentsReachTheGrid() throws {
        let terminal = try makeTerminal()
        feed(terminal, "hola\r\nañoñé ü")
        let (frame, dirty) = try read(terminal)
        #expect(dirty == .all)
        #expect(frame.columns == 20)
        #expect(frame.rows.count == 4)
        #expect(text(of: frame.rows[0]) == "hola")
        #expect(text(of: frame.rows[1]) == "añoñé ü")
        #expect(frame.cursor.row == 1)
        #expect(frame.cursor.column == 7)
    }

    @Test func colorsAndStylesAreResolved() throws {
        let terminal = try makeTerminal()
        feed(terminal, "\u{1B}[1;31mR\u{1B}[0m\u{1B}[38;2;1;2;3;48;2;4;5;6mT\u{1B}[0m\u{1B}[7mI\u{1B}[0m")
        let (frame, _) = try read(terminal)
        let row = frame.rows[0]
        #expect(row[0].attributes.contains(.bold))
        #expect(row[0].foreground == VTColor(red: 0xF0, green: 0x72, blue: 0x7B))
        #expect(row[1].foreground == VTColor(red: 1, green: 2, blue: 3))
        #expect(row[1].background == VTColor(red: 4, green: 5, blue: 6))
        #expect(row[2].foreground == frame.background)
        #expect(row[2].background == frame.foreground)
    }

    @Test func wideCharactersOccupyTwoCells() throws {
        let terminal = try makeTerminal()
        feed(terminal, "日x")
        let (frame, _) = try read(terminal)
        #expect(frame.rows[0][0].text == "日")
        #expect(frame.rows[0][0].attributes.contains(.wide))
        #expect(frame.rows[0][1].attributes.contains(.spacer))
        #expect(frame.rows[0][2].text == "x")
    }

    @Test func onlyChangedRowsAreDirtyAfterFirstFrame() throws {
        let terminal = try makeTerminal()
        let reader = try #require(VTFrameReader())
        var frame = VTFrame()
        feed(terminal, "uno\r\ndos")
        _ = reader.update(from: terminal, into: &frame)
        #expect(reader.update(from: terminal, into: &frame) == .none)
        feed(terminal, "\r\ntres")
        guard case .rows(let rows) = reader.update(from: terminal, into: &frame) else {
            Issue.record("expected partial update")
            return
        }
        #expect(rows.contains(2))
        #expect(!rows.contains(0))
        #expect(text(of: frame.rows[2]) == "tres")
    }

    @Test func selectAllIsCopiedAsPlainText() throws {
        let terminal = try makeTerminal()
        feed(terminal, "primera\r\nsegunda")
        terminal.selectAll()
        #expect(terminal.selectedText() == "primera\nsegunda")
        let (frame, _) = try read(terminal)
        #expect(frame.rows[0][0].attributes.contains(.selected))
        terminal.clearSelection()
        #expect(terminal.selectedText() == nil)
    }

    @Test func titleAndRepliesUseCallbacks() throws {
        let terminal = try makeTerminal()
        var title = ""
        var replies: [UInt8] = []
        terminal.onTitleChanged = { title = $0 }
        terminal.setWritePty { replies.append(contentsOf: $0) }
        feed(terminal, "\u{1B}]2;mi título\u{07}\u{1B}[6n")
        #expect(title == "mi título")
        #expect(String(decoding: replies, as: UTF8.self) == "\u{1B}[1;1R")
    }

    @Test func repeatedTitlesAreReportedOnce() throws {
        let terminal = try makeTerminal()
        var titles: [String] = []
        terminal.onTitleChanged = { titles.append($0) }
        feed(terminal, "\u{1B}]2;vim\u{07}\u{1B}]2;vim\u{07}\u{1B}]2;vim\u{07}\u{1B}]2;htop\u{07}\u{1B}]2;vim\u{07}")
        #expect(titles == ["vim", "htop", "vim"])
    }

    @Test func keyEncoderKeepsTextLongerThanItsInitialBuffer() throws {
        let terminal = try makeTerminal()
        let encoder = try #require(VTKeyEncoder())
        let long = String(repeating: "ñandú ", count: 60)
        let input = VTKeyInput(
            action: .press, keyCode: 0x00, modifiers: [], consumedModifiers: [], text: long, unshiftedCodepoint: 0x61,
            composing: false)
        #expect(String(decoding: encoder.encode(input, terminal: terminal, optionAsAlt: false), as: UTF8.self) == long)
        let short = VTKeyInput(
            action: .press, keyCode: 0x00, modifiers: [], consumedModifiers: [], text: "a", unshiftedCodepoint: 0x61,
            composing: false)
        #expect(encoder.encode(short, terminal: terminal, optionAsAlt: false) == [0x61])
    }

    @Test func keyEncoderHonoursOptionAsMeta() throws {
        let terminal = try makeTerminal()
        let encoder = try #require(VTKeyEncoder())
        let accent = VTKeyInput(
            action: .press, keyCode: 0x0E, modifiers: [.option], consumedModifiers: [.option], text: "é",
            unshiftedCodepoint: 0x65, composing: false)
        #expect(String(decoding: encoder.encode(accent, terminal: terminal, optionAsAlt: false), as: UTF8.self) == "é")
        let enter = VTKeyInput(
            action: .press, keyCode: 0x24, modifiers: [], consumedModifiers: [], text: nil, unshiftedCodepoint: 0x0D,
            composing: false)
        #expect(encoder.encode(enter, terminal: terminal, optionAsAlt: false) == [0x0D])
        let control = VTKeyInput(
            action: .press, keyCode: 0x08, modifiers: [.control], consumedModifiers: [], text: nil,
            unshiftedCodepoint: 0x63, composing: false)
        #expect(encoder.encode(control, terminal: terminal, optionAsAlt: false) == [0x03])
    }

    @Test func osc8HyperlinksAreReadFromTheGrid() throws {
        let terminal = try makeTerminal()
        feed(terminal, "\u{1B}]8;;https://ghostty.org\u{1B}\\enlace\u{1B}]8;;\u{1B}\\ fin")
        #expect(terminal.hyperlink(column: 2, row: 0) == "https://ghostty.org")
        #expect(terminal.hyperlink(column: 8, row: 0) == nil)
    }

    @Test func clipboardReadsAnswerWithBase64() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.setWritePty { replies.append(contentsOf: $0) }
        terminal.onClipboardRead = { "ñ" }
        feed(terminal, "\u{1B}]52;c;?\u{07}")
        #expect(String(decoding: replies, as: UTF8.self).contains(Data("ñ".utf8).base64EncodedString()))
    }

    @Test func promptMarksTellWhenTheCursorIsAtThePrompt() throws {
        let terminal = try makeTerminal()
        #expect(!terminal.isCursorAtPrompt)
        feed(terminal, "\u{1B}]133;A\u{07}$ \u{1B}]133;B\u{07}ls")
        #expect(terminal.isCursorAtPrompt)
        feed(terminal, "\r\n\u{1B}]133;C\u{07}salida")
        #expect(!terminal.isCursorAtPrompt)
    }

    @Test func scrollbarReportsScrollback() throws {
        let terminal = try makeTerminal(columns: 10, rows: 3)
        feed(terminal, (1...10).map { "l\($0)" }.joined(separator: "\r\n"))
        #expect(terminal.scrollbar.total == 10)
        #expect(terminal.scrollbar.length == 3)
        #expect(!terminal.scrollbar.isScrolledBack)
        terminal.scrollViewport(by: -2)
        #expect(terminal.scrollbar.isScrolledBack)
        terminal.scrollToBottom()
        #expect(!terminal.scrollbar.isScrolledBack)
    }

    @Test func resizeReflowsWrappedLines() throws {
        let terminal = try makeTerminal(columns: 10, rows: 4)
        feed(terminal, "abcdefghijKLMNO")
        terminal.resize(columns: 20, rows: 4, cellWidthPixels: 8, cellHeightPixels: 16)
        let (frame, _) = try read(terminal)
        #expect(text(of: frame.rows[0]) == "abcdefghijKLMNO")
    }

    @Test func scrollbackKeepsTheConfiguredLinesOnWideTerminals() throws {
        let terminal = try #require(
            VTTerminal(
                columns: 160, rows: 40, scrollbackLines: 5_000, palette: .midnight, cursorStyle: .bar,
                cursorBlink: true))
        let line = String(repeating: "x", count: 120)
        feed(terminal, (0..<8_000).map { "\($0) \(line)" }.joined(separator: "\r\n"))
        #expect(terminal.scrollbar.total >= 5_000)
        #expect(terminal.scrollbar.total < 8_000)
    }

    @Test func applyingConfigChangesTheScrollbackLimit() throws {
        let terminal = try makeTerminal(columns: 20, rows: 4)
        terminal.apply(scrollbackLines: 5_000, cursorStyle: .block, cursorBlink: false)
        feed(terminal, (0..<3_000).map { "l\($0)" }.joined(separator: "\r\n"))
        #expect(terminal.scrollbar.total >= 3_000)
        terminal.apply(scrollbackLines: 0, cursorStyle: .bar, cursorBlink: true)
        #expect(terminal.scrollbar.total < 3_000)
    }

    @Test func synchronizedOutputHoldsRendering() throws {
        let terminal = try makeTerminal()
        var released = 0
        terminal.onRenderHoldEnded = { released += 1 }
        #expect(terminal.renderHoldStart == nil)
        feed(terminal, "\u{1B}[?2026h")
        #expect(terminal.renderHoldStart != nil)
        feed(terminal, "texto\u{1B}[?2026l")
        #expect(terminal.renderHoldStart == nil)
        #expect(released == 1)
    }

    @Test func pasteIsBracketedOnlyWhenTheShellAsks() throws {
        #expect(TerminalSession.pasteEncoded("ls", bracketed: false) == Array("ls".utf8))
        let bracketed = try #require(TerminalSession.pasteEncoded("ls", bracketed: true))
        #expect(String(decoding: bracketed, as: UTF8.self) == "\u{1B}[200~ls\u{1B}[201~")
    }

    @Test func workingDirectoryURLsBecomePaths() {
        #expect(TerminalSession.resolvedDirectory("file://mac.local/Users/h/Proyectos") == "/Users/h/Proyectos")
        #expect(TerminalSession.resolvedDirectory("file://mac.local/Users/h/Mis%20Datos") == "/Users/h/Mis Datos")
        #expect(TerminalSession.resolvedDirectory("/tmp") == "/tmp")
    }

    @Test func shellReportedDirectoriesAreTakenVerbatim() {
        let prefix = "kitty-shell-cwd://mac.local"
        #expect(TerminalSession.resolvedDirectory(prefix + "/Users/h/C# demos") == "/Users/h/C# demos")
        #expect(TerminalSession.resolvedDirectory(prefix + "/Users/h/a?b") == "/Users/h/a?b")
        #expect(TerminalSession.resolvedDirectory(prefix + "/Users/h/100%20real") == "/Users/h/100%20real")
        #expect(TerminalSession.resolvedDirectory(prefix + "/Users/h/año nuevo") == "/Users/h/año nuevo")
    }

    @Test func alternateScrollIsOnUnlessAProgramTurnsItOff() throws {
        let terminal = try makeTerminal()
        #expect(terminal.mode(1007))
        feed(terminal, "\u{1B}[?1007l")
        #expect(!terminal.mode(1007))
    }

    @Test func softWrappedRowsAreFlaggedAndJoinedForLinks() throws {
        let terminal = try makeTerminal(columns: 20, rows: 4)
        feed(terminal, "ver https://example.com/una/ruta/larga fin\r\nx")
        let (frame, _) = try read(terminal)
        #expect(frame.wrapsIntoNextRow == [true, true, false, false])
        let first = try #require(VTRowText.logicalLine(in: frame, row: 0, column: 6))
        #expect(
            VTLinkDetector.url(in: first.text.text, columns: first.text.cellOfUnit, column: first.cell)?.absoluteString
                == "https://example.com/una/ruta/larga")
        let second = try #require(VTRowText.logicalLine(in: frame, row: 1, column: 2))
        #expect(
            VTLinkDetector.url(in: second.text.text, columns: second.text.cellOfUnit, column: second.cell)?
                .absoluteString == "https://example.com/una/ruta/larga")
        let third = try #require(VTRowText.logicalLine(in: frame, row: 3, column: 0))
        #expect(third.text.text.hasPrefix("x"))
    }
}
