import Foundation
import Testing

@testable import SystemProbe

struct FolderSizingTests {
    private func makeFolder(files: Int, bytes: Int) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("a/b")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        for index in 0..<files {
            let folder = index.isMultiple(of: 2) ? root : nested
            try Data(repeating: 7, count: bytes).write(to: folder.appendingPathComponent("f\(index).bin"))
        }
        return root
    }

    @Test func measuresNestedFilesByAllocatedSize() throws {
        let root = try makeFolder(files: 4, bytes: 10_000)
        defer { try? FileManager.default.removeItem(at: root) }
        let size = try #require(FolderSizing.measure(root))
        #expect(!size.isPartial)
        #expect(size.bytes >= 40_000)
        #expect(size.bytes < 400_000)
    }

    @Test func stopsAtTheItemLimitAndMarksThePartialResult() throws {
        let root = try makeFolder(files: 6, bytes: 100)
        defer { try? FileManager.default.removeItem(at: root) }
        let size = try #require(FolderSizing.measure(root, itemLimit: 3))
        #expect(size.isPartial)
        #expect(FolderSizing.format(size.bytes, isPartial: true).hasPrefix("> "))
    }

    @Test func formatsZeroAsKilobytes() {
        #expect(FolderSizing.format(0) == "0 KB")
    }

    @Test func reportsTheSizeOfEachImmediateSubfolder() throws {
        let root = try makeFolder(files: 4, bytes: 10_000)
        defer { try? FileManager.default.removeItem(at: root) }
        let size = try #require(FolderSizing.measure(root))
        let nested = try #require(size.subfolders[root.appendingPathComponent("a").path])
        #expect(nested >= 20_000)
        #expect(nested < size.bytes)
        #expect(size.subfolders.count == 1)
    }

    @Test func anUnreadableFolderHasNoSize() {
        #expect(FolderSizing.measure(URL(fileURLWithPath: "/no/existe/\(UUID().uuidString)")) == nil)
    }
}
