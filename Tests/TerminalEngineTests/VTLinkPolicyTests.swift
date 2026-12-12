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
        #expect(VTLinkPolicy.action(for: try #require(URL(string: "file:///Applications/Calculator.app"))) == .reveal)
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
}
