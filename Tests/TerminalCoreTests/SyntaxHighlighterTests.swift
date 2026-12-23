import Foundation
import Testing

@testable import TerminalCore

struct SyntaxHighlighterTests {
    @Test func swiftKeywordsStringsCommentsNumbersAndCalls() {
        let source = "let name = \"a \\\"b\\\" c\" // nota\nprint(0x1F, 1_000.5e-3)"
        let tokens = TokenText.highlight(source, as: .swift)
        #expect(tokens.contains(TokenText(.keyword, "let")))
        #expect(tokens.contains(TokenText(.string, "\"a \\\"b\\\" c\"")))
        #expect(tokens.contains(TokenText(.comment, "// nota")))
        #expect(tokens.contains(TokenText(.function, "print")))
        #expect(tokens.contains(TokenText(.number, "0x1F")))
        #expect(tokens.contains(TokenText(.number, "1_000.5e-3")))
    }

    @Test func swiftTypesAttributesAndMultilineStrings() {
        let source = "@MainActor final class View: NSView {\n let s = \"\"\"\n uno\n \"\"\"\n #if DEBUG\n}"
        let tokens = TokenText.highlight(source, as: .swift)
        #expect(tokens.contains(TokenText(.attribute, "@MainActor")))
        #expect(tokens.contains(TokenText(.type, "View")))
        #expect(tokens.contains(TokenText(.type, "NSView")))
        #expect(tokens.contains(TokenText(.string, "\"\"\"\n uno\n \"\"\"")))
        #expect(tokens.contains(TokenText(.keyword, "#if")))
    }

    @Test func blockCommentsSpanLines() {
        let tokens = TokenText.highlight("a /* uno\ndos */ b", as: .c)
        #expect(tokens == [TokenText(.comment, "/* uno\ndos */")])
    }

    @Test func memberAccessIsProperty() {
        let tokens = TokenText.highlight("view.frame.width", as: .swift)
        #expect(tokens == [TokenText(.property, "frame"), TokenText(.property, "width")])
    }

    @Test func javascriptTemplateLiteralsMarkInterpolation() {
        let tokens = TokenText.highlight("const s = `hola ${name}!`", as: .javascript)
        #expect(tokens.contains(TokenText(.keyword, "const")))
        #expect(tokens.contains(TokenText(.string, "`hola ")))
        #expect(tokens.contains(TokenText(.variable, "${name}")))
        #expect(tokens.contains(TokenText(.string, "!`")))
    }

    @Test func pythonTripleQuotesDecoratorsAndComments() {
        let source = "@dataclass\ndef run(x):\n    '''doc'''\n    return None  # fin"
        let tokens = TokenText.highlight(source, as: .python)
        #expect(tokens.contains(TokenText(.attribute, "@dataclass")))
        #expect(tokens.contains(TokenText(.keyword, "def")))
        #expect(tokens.contains(TokenText(.function, "run")))
        #expect(tokens.contains(TokenText(.string, "'''doc'''")))
        #expect(tokens.contains(TokenText(.constant, "None")))
        #expect(tokens.contains(TokenText(.comment, "# fin")))
    }

    @Test func rustMacrosLifetimesAndAttributes() {
        let source = "#[derive(Debug)]\nfn f<'a>(x: &'a str) -> u8 { println!(\"{}\", 'c'); 0 }"
        let tokens = TokenText.highlight(source, as: .rust)
        #expect(tokens.contains(TokenText(.attribute, "#[derive(Debug)]")))
        #expect(tokens.contains(TokenText(.function, "println!")))
        #expect(tokens.contains(TokenText(.string, "'c'")))
        #expect(tokens.contains(TokenText(.type, "str")))
        #expect(!tokens.contains { $0.kind == .string && $0.text.hasPrefix("'a") })
    }

    @Test func cPreprocessorIncludes() {
        let tokens = TokenText.highlight("#include <stdio.h>\nint main(void) { return 0; }", as: .c)
        #expect(tokens.prefix(2) == [TokenText(.keyword, "#include"), TokenText(.string, "<stdio.h>")])
        #expect(tokens.contains(TokenText(.type, "int")))
        #expect(tokens.contains(TokenText(.function, "main")))
    }

    @Test func sqlKeywordsAreCaseInsensitive() {
        let tokens = TokenText.highlight("SELECT name FROM users WHERE id = 'it''s' -- c", as: .sql)
        #expect(tokens.contains(TokenText(.keyword, "SELECT")))
        #expect(tokens.contains(TokenText(.keyword, "WHERE")))
        #expect(tokens.contains(TokenText(.string, "'it''s'")))
        #expect(tokens.contains(TokenText(.comment, "-- c")))
    }

    @Test func phpAndRubyVariables() {
        #expect(TokenText.highlight("$total = 1;", as: .php).first == TokenText(.variable, "$total"))
        #expect(TokenText.highlight("@name = 1", as: .ruby).first == TokenText(.variable, "@name"))
    }

    @Test func shellFilesUseTheCommandScanner() {
        let source = "if [ -f \"$HOME/.zshrc\" ]; then\n  echo ${PATH} # ruta\nfi"
        let tokens = TokenText.highlight(source, as: .shell)
        #expect(tokens.contains(TokenText(.keyword, "if")))
        #expect(tokens.contains(TokenText(.function, "[")))
        #expect(tokens.contains(TokenText(.property, "-f")))
        #expect(tokens.contains(TokenText(.variable, "$HOME")))
        #expect(tokens.contains(TokenText(.function, "echo")))
        #expect(tokens.contains(TokenText(.variable, "${PATH}")))
        #expect(tokens.contains(TokenText(.comment, "# ruta")))
        #expect(tokens.contains(TokenText(.keyword, "fi")))
    }

    @Test func makefileAndDockerfileVariables() {
        let make = TokenText.highlight("CC = clang\nbuild:\n\t$(CC) -o app # nota", as: .makefile)
        #expect(make.contains(TokenText(.variable, "$(CC)")))
        #expect(make.contains(TokenText(.comment, "# nota")))
        let docker = TokenText.highlight("FROM swift:6\nENV PATH=$PATH:/bin", as: .dockerfile)
        #expect(docker.contains(TokenText(.keyword, "FROM")))
        #expect(docker.contains(TokenText(.variable, "$PATH")))
    }

    @Test func jsonKeysDifferFromValues() {
        let tokens = TokenText.highlight(
            "{\"name\": \"terminal\", \"size\": -1.5e3, \"ok\": true, \"x\": null}", as: .json)
        #expect(
            tokens == [
                TokenText(.key, "\"name\""), TokenText(.string, "\"terminal\""), TokenText(.key, "\"size\""),
                TokenText(.number, "-1.5e3"), TokenText(.key, "\"ok\""), TokenText(.constant, "true"),
                TokenText(.key, "\"x\""), TokenText(.constant, "null"),
            ])
    }

    @Test func yamlKeysValuesAndComments() {
        let source =
            "# config\nserver:\n  port: 8080\n  name: \"web\" # nombre\n  tags: [a, b]\n  base: &base\n  - enabled: yes\n"
        let tokens = TokenText.highlight(source, as: .yaml)
        #expect(tokens.contains(TokenText(.comment, "# config")))
        #expect(tokens.contains(TokenText(.key, "server")))
        #expect(tokens.contains(TokenText(.key, "port")))
        #expect(tokens.contains(TokenText(.number, "8080")))
        #expect(tokens.contains(TokenText(.string, "\"web\"")))
        #expect(tokens.contains(TokenText(.comment, "# nombre")))
        #expect(tokens.contains(TokenText(.string, "a")))
        #expect(tokens.contains(TokenText(.variable, "&base")))
        #expect(tokens.contains(TokenText(.punctuation, "-")))
        #expect(tokens.contains(TokenText(.key, "enabled")))
        #expect(tokens.contains(TokenText(.constant, "yes")))
    }

    @Test func yamlBlockScalarsAreStrings() {
        let tokens = TokenText.highlight("run: |\n  echo a: b\n  echo c\nnext: 1", as: .yaml)
        #expect(tokens.contains(TokenText(.string, "echo a: b")))
        #expect(tokens.contains(TokenText(.key, "next")))
        #expect(!tokens.contains(TokenText(.key, "echo a")))
    }

    @Test func tomlSectionsKeysAndValues() {
        let source = "[package]\nname = \"th\" # nombre\nversion = 1\ndeps = [\n  \"a\",\n]\nok = true"
        let tokens = TokenText.highlight(source, as: .toml)
        #expect(tokens.contains(TokenText(.heading, "[package]")))
        #expect(tokens.contains(TokenText(.key, "name")))
        #expect(tokens.contains(TokenText(.string, "\"th\"")))
        #expect(tokens.contains(TokenText(.comment, "# nombre")))
        #expect(tokens.contains(TokenText(.number, "1")))
        #expect(tokens.contains(TokenText(.string, "\"a\"")))
        #expect(tokens.contains(TokenText(.constant, "true")))
    }

    @Test func iniSectionsAndComments() {
        let tokens = TokenText.highlight("; nota\n[core]\neditor = vim\n", as: .ini)
        #expect(
            tokens == [
                TokenText(.comment, "; nota"), TokenText(.heading, "[core]"), TokenText(.key, "editor"),
                TokenText(.operator, "="), TokenText(.string, "vim"),
            ])
    }

    @Test func dotenvKeysValuesAndExpansions() {
        let tokens = TokenText.highlight("# db\nexport URL=\"postgres://${HOST}\"\nDEBUG=1 # activo", as: .dotenv)
        #expect(tokens.contains(TokenText(.comment, "# db")))
        #expect(tokens.contains(TokenText(.keyword, "export")))
        #expect(tokens.contains(TokenText(.key, "URL")))
        #expect(tokens.contains(TokenText(.variable, "${HOST}")))
        #expect(tokens.contains(TokenText(.key, "DEBUG")))
        #expect(tokens.contains(TokenText(.string, "1")))
        #expect(tokens.contains(TokenText(.comment, "# activo")))
    }

    @Test func markdownHeadingsEmphasisCodeLinksAndLists() {
        let source = "# Título\n- **negrita** y `código` con [enlace](https://x.y)\n1. _uno_\n> cita"
        let tokens = TokenText.highlight(source, as: .markdown)
        #expect(tokens.contains(TokenText(.heading, "# Título")))
        #expect(tokens.contains(TokenText(.punctuation, "-")))
        #expect(tokens.contains(TokenText(.emphasis, "**negrita**")))
        #expect(tokens.contains(TokenText(.string, "`código`")))
        #expect(tokens.contains(TokenText(.link, "[enlace](https://x.y)")))
        #expect(tokens.contains(TokenText(.punctuation, "1.")))
        #expect(tokens.contains(TokenText(.emphasis, "_uno_")))
        #expect(tokens.contains(TokenText(.punctuation, ">")))
    }

    @Test func markdownFencedCodeIsHighlightedInItsLanguage() {
        let source = "Texto\n```swift\nlet x = 1\n```\n```\nplano\n```"
        let tokens = TokenText.highlight(source, as: .markdown)
        #expect(tokens.contains(TokenText(.punctuation, "```swift")))
        #expect(tokens.contains(TokenText(.keyword, "let")))
        #expect(tokens.contains(TokenText(.string, "plano\n")))
        #expect(!tokens.contains { $0.kind == .heading })
    }

    @Test func htmlTagsAttributesCommentsAndEntities() {
        let source = "<!-- c --><a href=\"/x\" hidden>&amp;</a><br/>"
        let tokens = TokenText.highlight(source, as: .html)
        #expect(
            tokens == [
                TokenText(.comment, "<!-- c -->"), TokenText(.punctuation, "<"), TokenText(.tag, "a"),
                TokenText(.attribute, "href"), TokenText(.string, "\"/x\""), TokenText(.attribute, "hidden"),
                TokenText(.punctuation, ">"), TokenText(.constant, "&amp;"), TokenText(.punctuation, "</"),
                TokenText(.tag, "a"), TokenText(.punctuation, ">"), TokenText(.punctuation, "<"),
                TokenText(.tag, "br"), TokenText(.punctuation, "/>"),
            ])
    }

    @Test func htmlEmbeddedScriptAndStyle() {
        let tokens = TokenText.highlight("<script>let a = 1</script><style>p { color: red }</style>", as: .html)
        #expect(tokens.contains(TokenText(.keyword, "let")))
        #expect(tokens.contains(TokenText(.property, "color")))
        #expect(tokens.filter { $0 == TokenText(.tag, "script") }.count == 2)
        #expect(tokens.filter { $0 == TokenText(.tag, "style") }.count == 2)
    }

    @Test func xmlDeclarationAndCData() {
        let tokens = TokenText.highlight("<?xml version=\"1.0\"?><k><![CDATA[x < y]]></k>", as: .xml)
        #expect(tokens.contains(TokenText(.tag, "xml")))
        #expect(tokens.contains(TokenText(.attribute, "version")))
        #expect(tokens.contains(TokenText(.string, "<![CDATA[x < y]]>")))
    }

    @Test func cssSelectorsPropertiesAndValues() {
        let source = "/* c */\n.card > a:hover, #main { margin: 0 4px; color: #fff !important; background: url(a.png) }"
        let tokens = TokenText.highlight(source, as: .css)
        #expect(tokens.contains(TokenText(.comment, "/* c */")))
        #expect(tokens.contains(TokenText(.type, ".card")))
        #expect(tokens.contains(TokenText(.tag, "a")))
        #expect(tokens.contains(TokenText(.attribute, ":hover")))
        #expect(tokens.contains(TokenText(.constant, "#main")))
        #expect(tokens.contains(TokenText(.property, "margin")))
        #expect(tokens.contains(TokenText(.number, "4px")))
        #expect(tokens.contains(TokenText(.number, "#fff")))
        #expect(tokens.contains(TokenText(.keyword, "!important")))
        #expect(tokens.contains(TokenText(.function, "url")))
        #expect(tokens.contains(TokenText(.string, "a.png")))
    }

    @Test func cssNestedRulesAreSelectors() {
        let tokens = TokenText.highlight(".a { &:hover { color: red; } }", as: .css)
        #expect(tokens.contains(TokenText(.attribute, ":hover")))
        #expect(tokens.contains(TokenText(.property, "color")))
        #expect(tokens.contains(TokenText(.constant, "red")))
    }

    @Test func diffLines() {
        let source = "diff --git a/x b/x\n@@ -1 +1 @@\n-viejo\n+nuevo\n contexto"
        let tokens = TokenText.highlight(source, as: .diff)
        #expect(
            tokens == [
                TokenText(.keyword, "diff --git a/x b/x"), TokenText(.heading, "@@ -1 +1 @@"),
                TokenText(.constant, "-viejo"), TokenText(.string, "+nuevo"),
            ])
    }

    @Test func plainHasNoTokens() {
        #expect(SyntaxHighlighter.tokens(in: "let x = 1", language: .plain).isEmpty)
    }

    @Test func rangesAreUTF16Offsets() {
        let source = "let 🎉 = \"ñ\""
        let tokens = SyntaxHighlighter.tokens(in: source, language: .swift)
        #expect(tokens.last?.range == 9..<12)
        #expect(TokenText.of(tokens, in: source).last == TokenText(.string, "\"ñ\""))
    }

    @Test func everyLanguageProducesSortedNonOverlappingTokens() {
        let sample = """
            # Título "x" 'y' `z` /* a */ // b -- c
            key: value = 1.5 [s] {"k": [1, true]} <a b="c">&lt;</a> $VAR ${X} @attr fn(x) .p
            ---
            + - @@ ``` ** _
            """
        for language in SyntaxLanguage.allCases {
            let tokens = SyntaxHighlighter.tokens(in: sample, language: language)
            #expect(TokenText.isWellFormed(tokens, length: sample.utf16.count), "\(language)")
        }
    }

    @Test func unterminatedConstructsDoNotOverrun() {
        let samples = ["\"abc", "/* abc", "`abc ${x", "'''abc", "<a href=\"x", "```\ncode", "{\"a\": \"b"]
        for language in SyntaxLanguage.allCases {
            for sample in samples {
                let tokens = SyntaxHighlighter.tokens(in: sample, language: language)
                #expect(TokenText.isWellFormed(tokens, length: sample.utf16.count), "\(language) \(sample)")
            }
        }
    }

    @Test func tokenizesOneMegabyteQuickly() {
        let chunk = """
            @MainActor final class Renderer: NSObject {
                private var cache: [String: Int] = [:]
                var total = 0 /* block comment */
                func draw(_ rect: CGRect, scale: Double = 2.0) -> Bool {
                    let label = "frame \\(rect.width) \\"quoted\\""
                    for index in 0..<0x10 where index % 2 == 0 { cache["k\\(index)"] = index * 1_000 }
                    return cache.isEmpty // done
                }
            }

            """
        let repeats = 1_048_576 / chunk.utf16.count + 1
        let source = String(repeating: chunk, count: repeats)
        let clock = ContinuousClock()
        var tokens: [SyntaxToken] = []
        let elapsed = clock.measure { tokens = SyntaxHighlighter.tokens(in: source, language: .swift) }
        #expect(tokens.count > repeats * 20)
        #expect(elapsed < .seconds(2))
    }

    @Test func aBlockScalarInsideAListEndsAtTheNextKey() {
        let tokens = TokenText.highlight("- run: |\n    echo\n  name: x", as: .yaml)
        #expect(tokens.contains { $0.text == "name" && $0.kind == .key })
    }
}
