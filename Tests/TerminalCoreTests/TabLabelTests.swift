import Testing

@testable import TerminalCore

struct TabLabelTests {
    private let home = "/Users/h"

    @Test func anIdleShellShowsTheFolder() {
        let label = TabLabel.make(
            workingDirectory: "/Users/h/Projects/app", runningCommand: nil, processName: nil, home: home)
        #expect(label == TabLabel(title: "app", symbol: "terminal", detail: "~/Projects/app"))
        #expect(TabLabel.make(workingDirectory: home, runningCommand: nil, processName: nil, home: home).title == "~")
    }

    @Test func aRunningProgramNamesTheTabAndPicksAnIcon() {
        let label = TabLabel.make(workingDirectory: home, runningCommand: nil, processName: "claude", home: home)
        #expect(label.title == "claude")
        #expect(label.symbol == "sparkles")
        #expect(TabLabel.symbol(for: "python3.12") == "chevron.left.forwardslash.chevron.right")
        #expect(TabLabel.symbol(for: "desconocido") == "play")
    }

    @Test func theProgramSkipsAssignmentsAndWrappers() {
        #expect(TabLabel.program(in: "FOO=1 sudo -E /usr/bin/make install") == "make")
        #expect(TabLabel.program(in: "  ") == nil)
    }
}
