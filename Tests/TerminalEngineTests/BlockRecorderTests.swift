import Foundation
import Testing
@testable import TerminalEngine

struct BlockRecorderTests {
    private func makeTerminal(columns: UInt16 = 30, rows: UInt16 = 10) throws -> VTTerminal {
        try #require(
            VTTerminal(
                columns: columns, rows: rows, scrollbackLines: 1000, palette: .midnight, cursorStyle: .bar,
                cursorBlink: true))
    }

    private func feed(_ terminal: VTTerminal, _ text: String) {
        Array(text.utf8).withUnsafeBytes { terminal.feed($0) }
    }

    private func run(_ command: String, output: [String], exit: Int) -> String {
        var text = "\u{1B}]133;A\u{07}$ \u{1B}]133;B\u{07}\(command)\r\n\u{1B}]133;C\u{07}"
        for line in output { text += line + "\r\n" }
        return text + "\u{1B}]133;D;\(exit)\u{07}"
    }

    private let prompt = "\u{1B}]133;A\u{07}$ \u{1B}]133;B\u{07}"

    @Test func eachCommandBecomesABlockWithItsOutcome() throws {
        let terminal = try makeTerminal()
        feed(terminal, run("ls -la", output: ["uno", "dos"], exit: 0) + run("false", output: [], exit: 1) + prompt)
        let blocks = terminal.blocks()
        #expect(blocks.count == 3)
        #expect(blocks[0].command == "ls -la")
        #expect(blocks[0].promptRow == 0)
        #expect(blocks[0].outputRow == 1)
        #expect(blocks[0].outcome == .succeeded)
        #expect(blocks[1].command == "false")
        #expect(blocks[1].promptRow == 3)
        #expect(blocks[1].outcome == .failed(1))
        #expect(!blocks[2].ran)
        #expect(terminal.blockOutput(id: blocks[0].id, untilRow: blocks[1].promptRow - 1) == "uno\ndos")
        #expect(terminal.blockOutput(id: blocks[1].id, untilRow: blocks[2].promptRow - 1) == "")
        #expect(terminal.blockCommand(id: blocks[1].id) == "false")
    }

    @Test func aRedrawnPromptDoesNotAddABlock() throws {
        let terminal = try makeTerminal()
        feed(terminal, prompt + "\r\n" + prompt)
        let blocks = terminal.blocks()
        #expect(blocks.count == 1)
        #expect(blocks[0].promptRow == 0)
    }

    @Test func theCommandIsReadFromTheInputCellsOnly() throws {
        let terminal = try makeTerminal(columns: 40)
        feed(terminal, prompt + "echo uno dos tres cuatro\u{1B}[s\u{1B}[1;35H\u{1B}]133;P;k=r\u{07}12:00\u{1B}[u\r\n")
        feed(terminal, "\u{1B}]133;C\u{07}uno dos tres cuatro\r\n\u{1B}]133;D;0\u{07}")
        #expect(terminal.blocks().first?.command == "echo uno dos tres cuatro")
    }

    @Test func aRunningCommandHasNoOutcomeYet() throws {
        let terminal = try makeTerminal()
        feed(terminal, prompt + "sleep 5\r\n\u{1B}]133;C\u{07}")
        let block = try #require(terminal.blocks().first)
        #expect(block.ran)
        #expect(block.outcome == .running)
    }

    @Test func blocksFollowTheirRowsIntoScrollback() throws {
        let terminal = try makeTerminal(columns: 30, rows: 4)
        for index in 0..<6 { feed(terminal, run("echo \(index)", output: ["\(index)"], exit: 0)) }
        feed(terminal, prompt)
        let blocks = terminal.blocks()
        #expect(blocks.count == 7)
        #expect(blocks.map(\.promptRow) == [0, 2, 4, 6, 8, 10, 12])
        let scrollbar = terminal.scrollbar
        #expect(scrollbar.offset == scrollbar.total - scrollbar.length)
        #expect(blocks.last!.promptRow - scrollbar.offset == 3)
    }

    @Test func clearingTheScrollbackDropsTheBlocksInIt() throws {
        let terminal = try makeTerminal(columns: 30, rows: 4)
        for index in 0..<6 { feed(terminal, run("echo \(index)", output: ["\(index)"], exit: 0)) }
        feed(terminal, "\u{1B}[3J")
        #expect(terminal.blocks().count < 6)
    }

    @Test func aFullResetForgetsEveryBlock() throws {
        let terminal = try makeTerminal()
        feed(terminal, run("ls", output: ["a"], exit: 0) + "\u{1B}c")
        #expect(terminal.blocks().isEmpty)
    }

    @Test func promptsOnTheAlternateScreenAreIgnored() throws {
        let terminal = try makeTerminal()
        feed(terminal, "\u{1B}[?1049h" + run("ls", output: ["a"], exit: 0) + "\u{1B}[?1049l")
        #expect(terminal.blocks().isEmpty)
    }
}

struct BlockSpanTests {
    private func block(_ id: Int, row: Int, ran: Bool = true) -> VTBlock {
        VTBlock(
            id: id, command: "", promptRow: row, outputRow: ran ? row + 1 : nil, started: ran ? Date() : nil,
            finished: nil, exitCode: nil)
    }

    @Test func eachBlockEndsWhereTheNextOneStarts() {
        let spans = VTSurfaceView.spans(
            for: [block(0, row: 0), block(1, row: 4), block(2, row: 9, ran: false)], total: 12)
        #expect(spans.map(\.firstRow) == [0, 4, 9])
        #expect(spans.map(\.lastRow) == [3, 8, 11])
        #expect(spans.map(\.isFirst) == [true, false, false])
    }

    @Test func aBlockIsNeverShorterThanItsPrompt() {
        let spans = VTSurfaceView.spans(for: [block(0, row: 5), block(1, row: 5)], total: 3)
        #expect(spans.allSatisfy { $0.lastRow >= $0.firstRow })
    }
}
