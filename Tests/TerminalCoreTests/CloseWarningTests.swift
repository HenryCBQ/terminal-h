import Testing
@testable import TerminalCore

struct CloseWarningTests {
    @Test func noRunningProcessNeedsNoWarning() {
        #expect(CloseWarning(scope: .pane, runningProcesses: []) == nil)
        #expect(CloseWarning(scope: .window, runningProcesses: [""]) == nil)
    }

    @Test func oneProcessIsNamed() throws {
        let warning = try #require(CloseWarning(scope: .pane, runningProcesses: ["vim"]))
        #expect(warning.title == "¿Cerrar este panel?")
        #expect(warning.detail == "Se terminará «vim», que sigue en ejecución.")
        #expect(warning.confirmTitle == "Cerrar")
    }

    @Test func severalProcessesAreListedOnceInOrder() throws {
        let warning = try #require(
            CloseWarning(scope: .application, runningProcesses: ["node", "vim", "node", "claude"]))
        #expect(warning.title == "¿Salir de terminal-h?")
        #expect(warning.detail == "Se terminarán «node», «vim» y «claude», que siguen en ejecución.")
        #expect(warning.confirmTitle == "Salir")
    }
}
