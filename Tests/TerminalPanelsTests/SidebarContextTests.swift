import Testing

@testable import TerminalPanels

struct SidebarContextTests {
    @Test func defaultsToNoTerminalProcesses() {
        let context = SidebarContext(workingDirectory: "/tmp")
        #expect(context.terminalProcessIDs.isEmpty)
        #expect(
            context
                != SidebarContext(workingDirectory: "/tmp", terminalProcessIDs: [42])
        )
    }

    @Test func everySectionHasSpanishTitleAndSymbol() {
        #expect(SidebarSection.allCases.map(\.title) == ["Archivos", "Sistema", "Procesos", "Apps"])
        #expect(SidebarSection.allCases.allSatisfy { !$0.symbolName.isEmpty })
    }
}
