import Foundation
import Testing

@testable import TerminalPanels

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

    @Test func fileSizeIsTheLogicalSizeAndFoldersHaveNone() throws {
        let root = try makeFolder(files: 1, bytes: 1_234)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(FolderSizing.fileSize(root.appendingPathComponent("f0.bin")) == 1_234)
        #expect(FolderSizing.fileSize(root) == nil)
    }

    @Test func formatsZeroAsKilobytes() {
        #expect(FolderSizing.format(0) == "0 KB")
    }
}
