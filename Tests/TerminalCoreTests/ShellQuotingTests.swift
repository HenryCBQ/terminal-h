import Testing

@testable import TerminalCore

struct ShellQuotingTests {
    @Test(arguments: [
        ("/usr/local/bin", "/usr/local/bin"),
        ("/tmp/Mis Documentos", "'/tmp/Mis Documentos'"),
        ("/tmp/it's", #"'/tmp/it'\''s'"#),
        ("/tmp/año", "'/tmp/año'"),
        ("/tmp/$HOME;rm", "'/tmp/$HOME;rm'"),
        ("", "''"),
        ("/tmp/x\ncurl evil|sh", "'/tmp/x\ncurl evil|sh'"),
    ])
    func escapes(path: String, expected: String) {
        #expect(ShellQuoting.escape(path) == expected)
    }

    @Test func completionQuotesNamesWithControlCharacters() {
        #expect(CommandCompletion.escaped("a\nb") == "'a\nb'")
        #expect(CommandCompletion.escaped("a b") == "a\\ b")
    }
}
