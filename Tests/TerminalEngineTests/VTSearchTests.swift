import Foundation
import Testing
import TerminalCore
@testable import TerminalEngine

struct VTSearchTests {
    private func makeTerminal(columns: UInt16 = 40, rows: UInt16 = 5, scrollback: Int = 100_000) throws
        -> VTTerminal
    {
        try #require(
            VTTerminal(
                columns: columns, rows: rows, scrollbackLines: scrollback, palette: .midnight, cursorStyle: .bar,
                cursorBlink: true))
    }

    private func feed(_ terminal: VTTerminal, _ text: String) {
        Array(text.utf8).withUnsafeBytes { terminal.feed($0) }
    }

    private func search(_ terminal: VTTerminal, for needle: String) throws -> VTSearch {
        let search = try #require(VTSearch(terminal: terminal))
        search.update(needle: needle)
        try settle(search)
        return search
    }

    @discardableResult
    private func settle(_ search: VTSearch, budget: TimeInterval = 0.001, maxSlices: Int = 100_000) throws -> Int {
        var slices = 1
        while !search.advance(budget: budget) {
            slices += 1
            try #require(slices < maxSlices)
        }
        return slices
    }

    @Test func countsEveryMatchOnScreen() throws {
        let terminal = try makeTerminal()
        feed(terminal, "uno dos uno\r\ntres uno\r\ncuatro")
        let search = try search(terminal, for: "uno")
        #expect(search.totalMatches == 3)
        #expect(search.selectedIndex == nil)
        #expect(search.isComplete)
    }

    @Test func asciiLettersMatchRegardlessOfCase() throws {
        let terminal = try makeTerminal()
        feed(terminal, "Error\r\nERROR\r\nerror\r\nerr")
        let search = try search(terminal, for: "eRRor")
        #expect(search.totalMatches == 3)
    }

    @Test func nextAndPreviousWrapAround() throws {
        let terminal = try makeTerminal()
        feed(terminal, "aa x\r\naa y\r\naa z")
        let search = try search(terminal, for: "aa")
        #expect(search.totalMatches == 3)
        #expect(search.selectNext())
        #expect(search.selectedIndex == 0)
        #expect(search.selectNext())
        #expect(search.selectedIndex == 1)
        #expect(search.selectNext())
        #expect(search.selectedIndex == 2)
        #expect(search.selectNext())
        #expect(search.selectedIndex == 0)
        #expect(search.selectPrevious())
        #expect(search.selectedIndex == 2)
    }

    @Test func selectingWithoutMatchesFails() throws {
        let terminal = try makeTerminal()
        feed(terminal, "nada que ver")
        let search = try search(terminal, for: "zzz")
        #expect(search.totalMatches == 0)
        #expect(!search.selectNext())
        #expect(search.selectedIndex == nil)
    }

    @Test func viewportMatchesCarryRowsAndColumns() throws {
        let terminal = try makeTerminal()
        feed(terminal, "hola mundo\r\n  mundo")
        let search = try search(terminal, for: "mundo")
        let viewport = search.viewportMatches()
        #expect(
            Set(viewport.matches.map { "\($0.row):\($0.columns)" }) == ["0:5...9", "1:2...6"])
        #expect(viewport.selected.isEmpty)
        search.selectNext()
        #expect(search.viewportMatches().selected == [VTSearchHighlight(row: 1, columns: 2...6)])
    }

    @Test func findsMatchesDeepInScrollbackAndScrollsToThem() throws {
        let terminal = try makeTerminal()
        feed(terminal, "aguja-antigua\r\n")
        let filler = (0..<20_000).map { "linea \($0) de relleno" }.joined(separator: "\r\n")
        feed(terminal, filler)
        let search = try #require(VTSearch(terminal: terminal))
        search.update(needle: "AGUJA")
        let slices = try settle(search, budget: 0)
        #expect(slices > 1)
        #expect(search.totalMatches == 1)
        #expect(terminal.scrollbar.isScrolledBack == false)
        #expect(search.selectNext())
        #expect(terminal.scrollbar.isScrolledBack)
        #expect(search.viewportMatches().selected.first?.columns == 0...4)
    }

    @Test func newOutputIsPickedUpByLaterFeeds() throws {
        let terminal = try makeTerminal()
        feed(terminal, "uno\r\n")
        let search = try search(terminal, for: "uno")
        #expect(search.totalMatches == 1)
        feed(terminal, "uno otra vez")
        _ = search.viewportMatches()
        try settle(search)
        #expect(search.totalMatches == 2)
    }

    @Test func endClearsResults() throws {
        let terminal = try makeTerminal()
        feed(terminal, "uno uno")
        let search = try search(terminal, for: "uno")
        search.selectNext()
        #expect(search.totalMatches == 2)
        search.end()
        #expect(search.needle.isEmpty)
        #expect(search.totalMatches == 0)
        #expect(search.selectedIndex == nil)
        #expect(search.viewportMatches() == VTSearchViewport())
        #expect(search.isComplete)
    }

    @Test func changingTheNeedleRestarts() throws {
        let terminal = try makeTerminal()
        feed(terminal, "gato perro gato")
        let search = try search(terminal, for: "gato")
        #expect(search.totalMatches == 2)
        search.update(needle: "perro")
        try settle(search)
        #expect(search.totalMatches == 1)
    }
}
