import Foundation
import Testing

@testable import TerminalCore

struct DiskChangePolicyTests {
    private let loaded = FileStamp(modificationDate: Date(timeIntervalSince1970: 100), size: 10)
    private let changed = FileStamp(modificationDate: Date(timeIntervalSince1970: 200), size: 12)

    @Test func unchangedFilesAreIgnored() {
        #expect(
            DiskChangePolicy.reaction(loaded: loaded, current: loaded, acknowledged: nil, hasLocalEdits: true)
                == .ignore)
    }

    @Test func cleanViewersReloadSilently() {
        #expect(
            DiskChangePolicy.reaction(loaded: loaded, current: changed, acknowledged: nil, hasLocalEdits: false)
                == .reload)
    }

    @Test func localEditsAreNeverReplacedWithoutAsking() {
        #expect(
            DiskChangePolicy.reaction(loaded: loaded, current: changed, acknowledged: nil, hasLocalEdits: true) == .warn
        )
        #expect(
            DiskChangePolicy.reaction(loaded: loaded, current: changed, acknowledged: changed, hasLocalEdits: true)
                == .ignore)
    }

    @Test func deletionIsReported() {
        #expect(
            DiskChangePolicy.reaction(loaded: loaded, current: nil, acknowledged: nil, hasLocalEdits: false) == .deleted
        )
    }

    @Test func savingOverAChangedFileNeedsConfirmation() {
        #expect(!DiskChangePolicy.mustConfirmOverwrite(loaded: loaded, current: loaded))
        #expect(DiskChangePolicy.mustConfirmOverwrite(loaded: loaded, current: changed))
        #expect(!DiskChangePolicy.mustConfirmOverwrite(loaded: loaded, current: nil))
    }

    @Test func stampsReadSizeAndDate() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("a.txt", text: "hola")
        let stamp = try #require(FileStamp.read(file))
        #expect(stamp.size == 4)
        #expect(stamp.modificationDate != nil)
        #expect(FileStamp.read(directory.url.appendingPathComponent("no-existe")) == nil)
    }

    @Test func sameSecondSameSizeEditsAreNoticed() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("a.txt", text: "hola")
        let date = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        let before = try #require(FileStamp.read(file))
        try Data("chao".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        let after = try #require(FileStamp.read(file))
        #expect(before.size == after.size && before.modificationDate == after.modificationDate)
        #expect(before != after)
        #expect(
            DiskChangePolicy.reaction(loaded: before, current: after, acknowledged: nil, hasLocalEdits: false)
                == .reload)
    }

    @Test func replacingTheFileChangesTheInode() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("a.txt", text: "hola")
        let before = try #require(FileStamp.read(file))
        let replacement = try directory.file("b.txt", text: "hola")
        let date = try #require(before.modificationDate)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: replacement.path)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: replacement)
        let after = try #require(FileStamp.read(file))
        #expect(before.inode != nil)
        #expect(before.inode != after.inode)
        #expect(before != after)
    }

    @Test func largeFilesAreNotHashed() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let small = try directory.file("small.txt", text: "x")
        let large = try directory.file("large.txt", data: Data(count: Int(FileStamp.contentHashLimit)))
        #expect(FileStamp.read(small)?.contentHash == FileStamp.fingerprint(Data("x".utf8)))
        #expect(FileStamp.read(large)?.contentHash == nil)
    }

    @Test func symlinksAreStampedByTheirTarget() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("real.txt", text: "hola mundo")
        let link = directory.url.appendingPathComponent("enlace.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(FileStamp.read(link) == FileStamp.read(file))
        try FileManager.default.removeItem(at: file)
        #expect(FileStamp.read(link) == nil)
    }
}
