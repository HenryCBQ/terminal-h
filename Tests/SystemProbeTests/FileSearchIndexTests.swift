import Foundation
import Testing

@testable import SystemProbe

struct FileSearchIndexTests {
    private func makeTree() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        for folder in ["src/core", "node_modules/pkg", ".git/objects", ".oculta"] {
            try manager.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for file in [
            "src/core/main.swift", "src/README.md", "node_modules/pkg/index.js", ".git/HEAD", ".env", ".oculta/x",
        ] {
            try Data("x".utf8).write(to: root.appendingPathComponent(file))
        }
        return root
    }

    @Test func listsFilesAndFoldersRelativeToTheRootSkippingHeavyAndHiddenOnes() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = FileSearchIndex.scan(root, showsHidden: false)
        let paths = Set(snapshot.files.map(\.relativePath))
        #expect(paths == ["src", "src/core", "src/core/main.swift", "src/README.md"])
        #expect(snapshot.isComplete)
        #expect(snapshot.files.first { $0.relativePath == "src/core" }?.isDirectory == true)
    }

    @Test func includesHiddenEntriesWhenAskedButNeverGitOrNodeModules() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = Set(FileSearchIndex.scan(root, showsHidden: true).files.map(\.relativePath))
        #expect(paths.contains(".env"))
        #expect(paths.contains(".oculta/x"))
        #expect(!paths.contains { $0.hasPrefix(".git") && $0 != ".gitignore" })
        #expect(!paths.contains { $0.hasPrefix("node_modules") })
    }

    @Test func stopsAtTheLimit() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = FileSearchIndex.scan(root, showsHidden: false, limit: 2)
        #expect(snapshot.files.count == 2)
        #expect(!snapshot.isComplete)
    }
}
