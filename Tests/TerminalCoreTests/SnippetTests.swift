import Foundation
import Testing
@testable import TerminalCore

struct SnippetTests {
    @Test func parsesPlaceholdersWithDefaultsOnce() {
        let snippet = Snippet(
            category: "git", title: "t", command: "git checkout {{rama:main}} && echo {{rama}} {{ msg }}")
        #expect(
            snippet.placeholders == [
                .init(name: "rama", defaultValue: "main"),
                .init(name: "msg", defaultValue: nil),
            ])
    }

    @Test func rendersValuesAndKeepsUnknownPlaceholders() {
        let snippet = Snippet(category: "git", title: "t", command: "git commit -m \"{{msg}}\" {{extra}}")
        #expect(snippet.render(["msg": "hola ñandú"]) == "git commit -m \"hola ñandú\" {{extra}}")
    }

    @Test func unquotedValuesAreQuotedForTheShell() {
        let snippet = Snippet(category: "a", title: "t", command: "mv {{origen}} {{destino}}")
        #expect(snippet.render(["origen": "mi archivo.txt", "destino": "it's"]) == #"mv 'mi archivo.txt' 'it'\''s'"#)
        #expect(snippet.render(["origen": "a.txt", "destino": "~/Docs/x y"]) == "mv a.txt ~/'Docs/x y'")
    }

    @Test func valuesInsideQuotesAreEscapedForThatQuote() {
        let double = Snippet(category: "a", title: "t", command: "git commit -m \"{{msg}}\"")
        #expect(double.render(["msg": #"a "b" $HOME `x`"#]) == #"git commit -m "a \"b\" \$HOME \`x\`""#)
        let single = Snippet(category: "a", title: "t", command: "find . -iname '*{{nombre}}*'")
        #expect(single.render(["nombre": "it's"]) == #"find . -iname '*it'\''s*'"#)
    }

    @Test func rawPlaceholdersAreInsertedVerbatim() {
        let snippet = Snippet(category: "a", title: "t", command: "caffeinate -dimsu {{comando*}}")
        #expect(snippet.placeholders == [.init(name: "comando", defaultValue: nil, isRaw: true)])
        #expect(snippet.render(["comando": "npm run build"]) == "caffeinate -dimsu npm run build")
    }

    @Test func missingPlaceholdersFallBackToDefaults() {
        let snippet = Snippet(category: "a", title: "t", command: "ping -c {{n:4}} {{host}}")
        #expect(snippet.firstMissingPlaceholder(["n": ""]) == 1)
        #expect(snippet.firstMissingPlaceholder(["host": "x"]) == nil)
        #expect(snippet.resolvedValues(["n": "", "host": "x"]) == ["n": "4", "host": "x"])
    }

    @Test func dangerDefaultsToFalse() throws {
        let json = #"[{"category":"a","title":"b","command":"c"}]"#
        let decoded = try JSONDecoder().decode([Snippet].self, from: Data(json.utf8))
        #expect(decoded.first?.isDangerous == false)
    }

    @Test func bundledSnippetsDecode() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/snippets/default.json")
        let snippets = try JSONDecoder().decode([Snippet].self, from: Data(contentsOf: file))
        #expect(snippets.count > 50)
        #expect(Set(snippets.map(\.id)).count == snippets.count)
    }

    @Test func userSnippetsOverrideBundledOnes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundled = directory.appendingPathComponent("bundled.json")
        let user = directory.appendingPathComponent("user.json")
        try JSONEncoder().encode([Snippet(category: "git", title: "Original", command: "git status")]).write(
            to: bundled)
        try JSONEncoder().encode([Snippet(category: "git", title: "Mío", command: "git status")]).write(to: user)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let catalog = SnippetCatalog(bundledFile: bundled, userFile: user, usage: defaults)
        catalog.reload()
        #expect(catalog.all.map(\.title) == ["Mío"])
    }

    @Test func valuesInsideCommandSubstitutionAreQuotedAsWords() {
        let snippet = Snippet(category: "x", title: "x", command: "echo \"n: $(wc -l {{f}})\" `cat {{f}}`")
        #expect(
            snippet.render(["f": "mi archivo.txt; id"])
                == "echo \"n: $(wc -l 'mi archivo.txt; id')\" `cat 'mi archivo.txt; id'`")
    }

    @Test func valuesInsideAnsiCQuotesEscapeBackslashes() {
        let snippet = Snippet(category: "x", title: "x", command: "printf $'{{t}}\\n'")
        #expect(snippet.render(["t": "a\\'b"]) == "printf $'a\\\\\\'b\\n'")
    }

    @Test func templateBracesOfOtherToolsAreNotPlaceholders() {
        let snippet = Snippet(
            category: "x", title: "x", command: "docker ps --format '{{.Names}} {{json .}}' {{nombre}}")
        #expect(snippet.placeholders.map(\.name) == ["nombre"])
    }
}
