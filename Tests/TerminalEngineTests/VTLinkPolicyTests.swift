import Foundation
import Testing
@testable import TerminalEngine

struct VTLinkPolicyTests {
    @Test func webAndMailLinksOpen() throws {
        for link in ["https://ghostty.org", "http://localhost:3000", "mailto:yo@example.com", "HTTPS://A.B"] {
            #expect(VTLinkPolicy.action(for: try #require(URL(string: link))) == .open)
        }
    }

    @Test func fileLinksAreRevealedInsteadOfOpened() throws {
        #expect(VTLinkPolicy.action(for: try #require(URL(string: "file:///Applications/Calculator.app"))) == .file)
    }

    @Test func otherSchemesAreRejected() throws {
        for link in ["javascript:alert(1)", "ssh://host", "x-apple.systempreferences:", "vscode://file/a"] {
            #expect(VTLinkPolicy.action(for: try #require(URL(string: link))) == .reject)
        }
    }
}

struct VTCursorMotionTests {
    private func row(_ text: String, columns: Int) -> [VTCell] {
        var cells: [VTCell] = []
        let foreground = VTColor(red: 0, green: 0, blue: 0)
        for character in text {
            let wide = character.unicodeScalars.first.map { $0.value >= 0x1100 } ?? false
            cells.append(
                VTCell(
                    text: String(character), foreground: foreground, background: nil, attributes: wide ? [.wide] : []))
            if wide { cells.append(VTCell(text: "", foreground: foreground, background: nil, attributes: [.spacer])) }
        }
        while cells.count < columns { cells.append(.blank(foreground)) }
        return cells
    }

    @Test func narrowTextMovesOneArrowPerCell() {
        let rows = [row("$ echo hola", columns: 20)]
        let presses = VTCursorMotion.arrowPresses(
            in: rows, columns: 20, from: VTCellPosition(column: 11, row: 0), to: VTCellPosition(column: 7, row: 0))
        #expect(presses == -4)
    }

    @Test func wideCharactersCountAsOneArrow() {
        let rows = [row("$ 日本 ok", columns: 20)]
        let presses = VTCursorMotion.arrowPresses(
            in: rows, columns: 20, from: VTCellPosition(column: 2, row: 0), to: VTCellPosition(column: 7, row: 0))
        #expect(presses == 3)
    }

    @Test func wrappedInputContinuesOnTheNextRow() {
        let rows = [row("$ abcde", columns: 7), row("fgh", columns: 7)]
        let presses = VTCursorMotion.arrowPresses(
            in: rows, columns: 7, from: VTCellPosition(column: 3, row: 1), to: VTCellPosition(column: 2, row: 0))
        #expect(presses == -8)
    }

    @Test func hardLineBreaksCountAsOneArrow() {
        let rows = [row("$ echo a", columns: 20), row("b", columns: 20)]
        let presses = VTCursorMotion.arrowPresses(
            in: rows, columns: 20, wraps: [false, false], from: VTCellPosition(column: 1, row: 1),
            to: VTCellPosition(column: 7, row: 0))
        #expect(presses == -3)
    }

    @Test func pressesAreCappedForFarClicks() {
        let rows = (0..<40).map { _ in row(String(repeating: "x", count: 80), columns: 80) }
        let presses = VTCursorMotion.arrowPresses(
            in: rows, columns: 80, from: VTCellPosition(column: 79, row: 39), to: VTCellPosition(column: 0, row: 0))
        #expect(presses == -VTCursorMotion.maximumPresses)
    }

    @Test func inputRowsSpanThePromptAndContinuationRows() {
        let rows = [
            row("salida vieja", columns: 10), row("$ echo uno", columns: 10), row("dos tres", columns: 10),
            row("", columns: 10), row("", columns: 10),
        ]
        #expect(VTCursorMotion.inputRows(in: rows, promptRow: 1, cursorRow: 1) == 1...2)
        #expect(VTCursorMotion.inputRows(in: rows, promptRow: nil, cursorRow: 2) == 2...2)
        #expect(VTCursorMotion.inputRows(in: rows, promptRow: -5, cursorRow: 1) == 0...2)
        #expect(VTCursorMotion.inputRows(in: rows, promptRow: 1, cursorRow: 9) == nil)
    }
}
