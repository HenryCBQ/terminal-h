import Testing

@testable import TerminalPanels

struct ShellQuotingTests {
    @Test(arguments: [
        ("/usr/local/bin", "/usr/local/bin"),
        ("/tmp/Mis Documentos", "'/tmp/Mis Documentos'"),
        ("/tmp/it's", #"'/tmp/it'\''s'"#),
        ("/tmp/año", "'/tmp/año'"),
        ("/tmp/$HOME;rm", "'/tmp/$HOME;rm'"),
        ("", "''"),
    ])
    func escapes(path: String, expected: String) {
        #expect(ShellQuoting.escape(path) == expected)
    }
}
