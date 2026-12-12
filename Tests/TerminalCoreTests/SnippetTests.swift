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
}
