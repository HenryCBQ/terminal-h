import Testing

@testable import TerminalEngine

struct SessionExecuteTests {
    @Test func singleLineCommandsAreTypedWithReturnInOneWrite() {
        let bytes = TerminalSession.typedCommand("cd /Users/h/Mis\\ Datos")
        #expect(bytes == [0x05, 0x15] + Array("cd /Users/h/Mis\\ Datos".utf8) + [0x0D])
    }

    @Test func anEmptyCommandClearsTheLineAndPressesReturn() {
        #expect(TerminalSession.typedCommand("") == [0x05, 0x15, 0x0D])
    }

    @Test func accentsAreTypedAsUTF8() {
        #expect(TerminalSession.typedCommand("echo «año»") == [0x05, 0x15] + Array("echo «año»".utf8) + [0x0D])
    }

    @Test func commandsWithControlCharactersAreNotTyped() {
        #expect(TerminalSession.typedCommand("for f in *\ndo echo $f\ndone") == nil)
        #expect(TerminalSession.typedCommand("printf 'a\tb'") == nil)
    }
}
