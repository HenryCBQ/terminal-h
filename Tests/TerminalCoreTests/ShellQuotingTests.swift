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

    @Test func quotesFollowedByCombiningMarksAreStillEscaped() {
        let hostile = "a'\u{301}; touch /tmp/x; '.txt"
        #expect(ShellQuoting.escape(hostile) == "'a'\\''\u{301}; touch /tmp/x; '\\''.txt'")
        #expect(ShellQuoting.insideDoubleQuotes("a\"\u{301}$b") == "a\\\"\u{301}\\$b")
        #expect(CommandCompletion.escaped("a(\u{301}b") == "a\\(\u{301}b")
    }

    @Test func historyExpansionIsNeutralizedInsideDoubleQuotes() {
        #expect(ShellQuoting.insideDoubleQuotes("abc!def") == "abc\"'!'\"def")
    }

    @Test func completionKeepsALeadingTildeOnly() {
        #expect(CommandCompletion.escaped("~/a~b") == "~/a\\~b")
    }

    @Test func aLeadingEqualsSignIsQuotedForZsh() {
        #expect(ShellQuoting.escape("=ls") == "'=ls'")
        #expect(ShellQuoting.escape("a=b") == "a=b")
    }
}
