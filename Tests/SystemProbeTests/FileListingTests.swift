import Foundation
import Testing

@testable import SystemProbe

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

    @Test func cachesTheLogicalSizeOfFilesOnly() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(repeating: 1, count: 1_234).write(to: root.appendingPathComponent("sized.bin"))
        let entries = try #require(FileListing.entries(in: root, showsHidden: false))
        #expect(entries.first { $0.name == "sized.bin" }?.size == 1_234)
        #expect(entries.first { $0.name == "src" }?.size == nil)
    }

    @Test func followsSymbolicLinksForKindAndSize() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(repeating: 1, count: 10).write(to: root.appendingPathComponent("target.bin"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link.bin"), withDestinationURL: root.appendingPathComponent("target.bin"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked"), withDestinationURL: root.appendingPathComponent("src"))
        let entries = try #require(FileListing.entries(in: root, showsHidden: false))
        let file = try #require(entries.first { $0.name == "link.bin" })
        #expect(file.isSymbolicLink)
        #expect(file.size == 10)
        let folder = try #require(entries.first { $0.name == "linked" })
        #expect(folder.isExpandable)
        let parent = FileListing.resolvedPath(of: root)
        #expect(FileListing.resolvedPath(of: folder, inResolvedParent: parent) == parent + "/src")
        let plain = try #require(entries.first { $0.name == "src" })
        #expect(FileListing.resolvedPath(of: plain, inResolvedParent: parent) == parent + "/src")
        #expect(FileListing.resolvedPath(of: plain, inResolvedParent: "/") == "/src")
    }
}
