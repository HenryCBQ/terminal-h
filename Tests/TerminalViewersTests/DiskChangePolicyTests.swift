import Foundation
import Testing

@testable import TerminalViewers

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
}
