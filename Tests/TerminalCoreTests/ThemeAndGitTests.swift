import Foundation
import Testing

@testable import TerminalCore

struct ThemeCatalogTests {
    @Test func themesHaveUniqueIdsAndFullPalettes() {
        let ids = ThemePalette.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ThemePalette.all.allSatisfy { $0.ansi.count == 16 })
    }

    @Test func namesResolveIgnoringCaseAndAccentsAndFallBack() {
        #expect(ThemePalette.named("OCÉANO") == .ocean)
        #expect(ThemePalette.named("papel").isLight)
        #expect(ThemePalette.named("no-existe") == .midnight)
        #expect(ThemePalette.named(nil) == .midnight)
    }

    @Test func configDefaultsAndDecodesTheNewKeys() throws {
        #expect(AppConfig.defaults.theme == "medianoche")
        let decoded = try JSONDecoder().decode(
            AppConfig.self, from: Data(#"{"theme":"grafito","inputEditor":false}"#.utf8))
        #expect(decoded.theme == "grafito")
        #expect(!decoded.inputEditor)
        #expect(decoded.statusBar)
    }
}

struct GitHeadTests {
    @Test func parsesBranchesAndDetachedHeads() {
        #expect(GitHead.parse(head: "ref: refs/heads/feat/fases\n") == "feat/fases")
        #expect(GitHead.parse(head: "6e43047a1b2c3d4e5f\n") == "6e43047")
        #expect(GitHead.parse(head: "basura") == nil)
    }

    @Test func findsTheRepositoryFromASubfolderAndFollowsWorktreeLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let git = root.appendingPathComponent("repo/.git")
        try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
        try "ref: refs/heads/main\n".write(to: git.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        let nested = root.appendingPathComponent("repo/a/b")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        #expect(GitHead.branch(at: nested.path) == "main")

        let linked = root.appendingPathComponent("worktrees/w1")
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        try "ref: refs/heads/otra\n".write(to: linked.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        let worktree = root.appendingPathComponent("wt")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        try "gitdir: \(linked.path)\n".write(
            to: worktree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        #expect(GitHead.branch(at: worktree.path) == "otra")
        #expect(GitHead.branch(at: root.path) == nil)
    }

    @Test func ignoresAHeadThatIsNotARegularFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let gitDirectory = root.appendingPathComponent(".git")
        try FileManager.default.createDirectory(at: gitDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(mkfifo(gitDirectory.appendingPathComponent("HEAD").path, 0o600) == 0)
        #expect(GitHead.branch(at: root.path) == nil)
    }
}

struct ConfigTextTests {
    @Test func aNullSettingIsReplacedInsteadOfDuplicated() {
        #expect(ConfigText.setting("theme", to: "papel", in: "{\"theme\": null}") == "{\"theme\": \"papel\"}")
    }

    @Test func replacesAnExistingValueKeepingTheRestOfTheFile() {
        let text = "{\n  \"fontSize\": 14,\n  \"theme\" : \"medianoche\",\n  \"shell\": \"\"\n}\n"
        let updated = ConfigText.setting("theme", to: "papel", in: text)
        #expect(updated == "{\n  \"fontSize\": 14,\n  \"theme\" : \"papel\",\n  \"shell\": \"\"\n}\n")
    }

    @Test func insertsTheKeyWhenMissing() throws {
        let text = "{\n    \"fontSize\": 14\n}\n"
        let updated = ConfigText.setting("theme", to: "grafito", in: text)
        #expect(updated == "{\n    \"theme\": \"grafito\",\n    \"fontSize\": 14\n}\n")
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(updated.utf8))
        #expect(decoded.theme == "grafito")
        #expect(decoded.fontSize == 14)
    }

    @Test func fillsAnEmptyObject() throws {
        let updated = ConfigText.setting("theme", to: "oceano", in: "{}")
        #expect(try JSONDecoder().decode(AppConfig.self, from: Data(updated.utf8)).theme == "oceano")
    }
}
