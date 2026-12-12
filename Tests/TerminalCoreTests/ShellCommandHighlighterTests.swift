import Testing

@testable import TerminalCore

struct ShellCommandHighlighterTests {
    private func highlight(_ command: String) -> [TokenText] {
        TokenText.of(ShellCommandHighlighter.tokens(in: command), in: command)
    }

    private func names(_ command: String) -> [String] {
        ShellCommandHighlighter.commandNames(in: command).map(\.name)
    }

    @Test func commandOptionsAndArguments() {
        #expect(
            highlight("git commit -m \"fix \\\"x\\\"\" --amend --author=yo 42")
                == [
                    TokenText(.function, "git"), TokenText(.property, "-m"), TokenText(.string, "\"fix \\\"x\\\"\""),
                    TokenText(.property, "--amend"), TokenText(.property, "--author=yo"), TokenText(.number, "42"),
                ])
    }

    @Test func pipelinesAndListsStartNewCommands() {
        let command = "ls -la | grep foo && echo ok || exit 1; pwd & jobs"
        #expect(names(command) == ["ls", "grep", "echo", "exit", "pwd", "jobs"])
        let operators = highlight(command).filter { $0.kind == .operator }.map(\.text)
        #expect(operators == ["|", "&&", "||", ";", "&"])
    }

    @Test func assignmentsAndPrecommandsAreSkipped() {
        let command = "FOO=1 BAR=\"x y\" sudo -u root env -i nohup make test"
        #expect(names(command) == ["sudo", "env", "nohup", "make"])
        let tokens = highlight(command)
        #expect(tokens.contains(TokenText(.variable, "FOO")))
        #expect(tokens.contains(TokenText(.string, "\"x y\"")))
        #expect(tokens.contains(TokenText(.property, "-u")))
        #expect(!tokens.contains(TokenText(.function, "root")))
        #expect(tokens.contains(TokenText(.function, "make")))
        #expect(!tokens.contains(TokenText(.function, "test")))
    }

    @Test func variablesAndSubstitutions() {
        let command = "echo $HOME ${PATH:-x} \"$USER y\" $(date +%s) `id -u`"
        let tokens = highlight(command)
        #expect(tokens.contains(TokenText(.variable, "$HOME")))
        #expect(tokens.contains(TokenText(.variable, "${PATH:-x}")))
        #expect(tokens.contains(TokenText(.variable, "$USER")))
        #expect(tokens.contains(TokenText(.string, " y\"")))
        #expect(tokens.contains(TokenText(.variable, "$(")))
        #expect(tokens.contains(TokenText(.variable, ")")))
        #expect(tokens.contains(TokenText(.function, "date")))
        #expect(tokens.contains(TokenText(.function, "id")))
        #expect(names(command) == ["echo", "date", "id"])
    }

    @Test func quotedStringsOfEveryKind() {
        let tokens = highlight("printf 'a $b' $'tab\\t' \"c\"")
        #expect(
            tokens == [
                TokenText(.function, "printf"), TokenText(.string, "'a $b'"), TokenText(.string, "$'tab\\t'"),
                TokenText(.string, "\"c\""),
            ])
    }

    @Test func redirections() {
        let command = "make > out.log 2>&1 < in.txt 2> err &> all >> app"
        let operators = highlight(command).filter { $0.kind == .operator }.map(\.text)
        #expect(operators == [">", "2>&1", "<", "2>", "&>", ">>"])
        #expect(names(command) == ["make"])
    }

    @Test func commentsOnlyAtWordStart() {
        #expect(highlight("echo a#b # nota").last == TokenText(.comment, "# nota"))
        #expect(!highlight("echo a#b").contains { $0.kind == .comment })
    }

    @Test func subshellsAndProcessSubstitution() {
        #expect(names("(cd src && make) | tee log") == ["cd", "make", "tee"])
        #expect(names("diff <(ls a) <(ls b)") == ["diff", "ls", "ls"])
    }

    @Test func keywordsAreNotCommands() {
        let command = "for f in *.txt; do wc -l $f; done"
        #expect(names(command) == ["wc"])
        let keywords = highlight(command).filter { $0.kind == .keyword }.map(\.text)
        #expect(keywords == ["for", "in", "do", "done"])
    }

    @Test func commandRangesAreUTF16() throws {
        let command = "echo ñandú | wc -c"
        let wc = try #require(ShellCommandHighlighter.commandNames(in: command).last)
        #expect(wc.name == "wc")
        #expect(wc.range == 13..<15)
    }

    @Test func emptyAndPartialInputIsSafe() {
        for command in ["", " ", "|", "\"open", "$(", "echo ${", "a=(1 2", "cat <<"] {
            let tokens = ShellCommandHighlighter.tokens(in: command)
            #expect(TokenText.isWellFormed(tokens, length: command.utf16.count), "\(command)")
        }
    }

    @Test func heredocBodiesAreStrings() {
        let tokens = TokenText.highlight("cat <<EOF\nhola $x\nEOF\necho fin", as: .shell)
        #expect(tokens.contains(TokenText(.string, "hola $x\nEOF")))
        #expect(tokens.contains(TokenText(.function, "echo")))
    }
}
