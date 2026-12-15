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

    @Test func aSymbolicLinkAsRootIsFollowed() throws {
        let root = try makeTree()
        let link = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        defer {
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.removeItem(at: root)
        }
        let paths = Set(FileSearchIndex.scan(link, showsHidden: false).files.map(\.relativePath))
        #expect(paths == ["src", "src/core", "src/core/main.swift", "src/README.md"])
    }

    @Test func changesInsideSkippedFoldersDoNotTouchTheIndex() {
        #expect(FileSearchIndex.isSkipped("/r/.git/objects/ab", under: "/r"))
        #expect(FileSearchIndex.isSkipped("/r/app/node_modules", under: "/r"))
        #expect(!FileSearchIndex.isSkipped("/r/src/core", under: "/r"))
        #expect(!FileSearchIndex.isSkipped("/r", under: "/r"))
        #expect(!FileSearchIndex.isSkipped("/otro/.git", under: "/r"))
    }
}
