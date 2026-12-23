import Foundation
import SystemProbe
import Testing

@testable import TerminalPanels

struct FileNodeTests {
    private func makeFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: root.appendingPathComponent("src/deep"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("b10.txt"))
        try Data().write(to: root.appendingPathComponent("b9.txt"))
        return root
    }

    @Test func mergeKeepsExistingNodes() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let node = FileNode(root: FileListing.entry(for: root))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        let source = try #require(node.children?.first)
        source.children = []
        try Data().write(to: root.appendingPathComponent("a.txt"))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        #expect(node.children?.first === source)
        #expect(node.children?.map(\.name) == ["src", "a.txt", "b9.txt", "b10.txt"])
        #expect(node.loadedDirectories().count == 2)
    }

    @Test func aFileThatGrowsKeepsItsNode() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let node = FileNode(root: FileListing.entry(for: root))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        let file = try #require(node.children?.first { $0.name == "b9.txt" })
        try Data("contenido nuevo".utf8).write(to: file.url)
        node.merge(FileListing.entries(in: root, showsHidden: false))
        #expect(node.children?.first { $0.name == "b9.txt" } === file)
        #expect(file.entry.size == 15)
    }

    @Test func childrenInheritTheResolvedPathOfTheirParent() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let node = FileNode(root: FileListing.entry(for: root))
        #expect(node.resolvedPath == FileListing.resolvedPath(of: root))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        let source = try #require(node.children?.first)
        #expect(source.resolvedPath == FileListing.resolvedPath(of: root.appendingPathComponent("src")))
        source.merge(FileListing.entries(in: source.url, showsHidden: false))
        let deep = try #require(source.children?.first)
        #expect(node.node(atResolvedPath: deep.resolvedPath) === deep)
        let file = try #require(node.children?.last)
        #expect(node.node(atResolvedPath: file.resolvedPath) === file)
        #expect(node.node(atResolvedPath: node.resolvedPath + "/missing") == nil)
        #expect(node.node(atResolvedPath: "/elsewhere") == nil)
    }

    @Test func aFolderNeedsListingOnlyOnceUntilItArrives() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let node = FileNode(root: FileListing.entry(for: root))
        #expect(node.needsListing)
        node.isLoading = true
        #expect(!node.needsListing)
        node.merge(FileListing.entries(in: root, showsHidden: false))
        #expect(!node.isLoading)
        #expect(!node.needsListing)
    }

    @Test func marksUnreadableFolders() {
        let node = FileNode(
            FileEntry(name: "x", url: URL(fileURLWithPath: "/x"), isDirectory: true, isPackage: false),
            resolvedPath: "/x")
        node.merge(nil)
        #expect(node.isUnreadable)
        #expect(node.children?.isEmpty == true)
    }
}
