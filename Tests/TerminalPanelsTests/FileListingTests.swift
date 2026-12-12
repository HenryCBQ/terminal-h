import Foundation
import Testing

@testable import TerminalPanels

struct FileListingTests {
    private func makeFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("b10.txt"))
        try Data().write(to: root.appendingPathComponent("b9.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden"))
        return root
    }

    @Test func listsDirectoriesFirstWithoutHiddenFiles() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let names = try #require(FileListing.entries(in: root, showsHidden: false)).map(\.name)
        #expect(names == ["src", "b9.txt", "b10.txt"])
    }

    @Test func includesHiddenFilesOnRequest() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let names = try #require(FileListing.entries(in: root, showsHidden: true)).map(\.name)
        #expect(names.contains(".hidden"))
    }

    @Test func returnsNilForMissingFolder() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(FileListing.entries(in: missing, showsHidden: false) == nil)
    }

    @Test func mergeKeepsExistingNodes() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let node = FileNode(FileListing.entry(for: root))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        let source = try #require(node.children?.first)
        source.children = []
        try Data().write(to: root.appendingPathComponent("a.txt"))
        node.merge(FileListing.entries(in: root, showsHidden: false))
        #expect(node.children?.first === source)
        #expect(node.children?.map(\.name) == ["src", "a.txt", "b9.txt", "b10.txt"])
        #expect(node.loadedDirectories().count == 2)
    }

    @Test func marksUnreadableFolders() {
        let node = FileNode(FileEntry(name: "x", url: URL(fileURLWithPath: "/x"), isDirectory: true, isPackage: false))
        node.merge(nil)
        #expect(node.isUnreadable)
        #expect(node.children?.isEmpty == true)
    }
}
