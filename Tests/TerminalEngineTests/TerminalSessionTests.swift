import Foundation
import Testing
import TerminalCore
@testable import TerminalEngine

struct TerminalSessionTests {
    private func makeSession() throws -> TerminalSession {
        var config = AppConfig.defaults
        config.inputEditor = false
        return try #require(
            TerminalSession(config: config, palette: .midnight, resourcesDirectory: nil, workingDirectory: nil))
    }

    private func text(of row: [VTCell]) -> String {
        row.map { $0.text.isEmpty ? " " : $0.text }.joined().trimmingCharacters(in: .whitespaces)
    }

    @Test func multiLinePastesNeedConfirmationOnlyWithoutBracketedPaste() {
        #expect(TerminalSession.pasteNeedsConfirmation("ls\nrm -rf build", bracketed: false))
        #expect(TerminalSession.pasteNeedsConfirmation("ls\r", bracketed: false))
        #expect(!TerminalSession.pasteNeedsConfirmation("ls -la «año»", bracketed: false))
        #expect(!TerminalSession.pasteNeedsConfirmation("ls\nrm -rf build", bracketed: true))
    }

    @Test func declinedUnsafePastesAreNotSent() throws {
        let session = try makeSession()
        var asked: [String] = []
        session.confirmUnsafePaste = { text in
            asked.append(text)
            return false
        }
        session.pasteFromUser("echo uno")
        session.pasteFromUser("echo uno\necho dos")
        #expect(asked == ["echo uno\necho dos"])
    }

    @Test func clearScreenFeedsTheTerminalOnTheIOQueue() throws {
        let session = try makeSession()
        session.feedLocally("hola\r\nmundo")
        session.clearScreen()
        session.ioQueue.sync {}
        let reader = try #require(VTFrameReader())
        var frame = VTFrame()
        _ = reader.update(from: session.terminal, into: &frame)
        #expect(frame.rows.allSatisfy { text(of: $0).isEmpty })
        #expect(frame.cursor.row == 0)
    }

    @Test func foregroundProcessIsCachedUntilInvalidated() throws {
        let session = try makeSession()
        let now = Date()
        #expect(session.foregroundProcess(at: now) == nil)
        #expect(session.foregroundProcess(at: now.addingTimeInterval(0.1)) == nil)
        session.invalidateForegroundProcess()
        #expect(session.foregroundProcess(at: now) == nil)
    }

    @Test func stalePromptFilesAreSwept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stale = directory.appendingPathComponent("stale")
        let fresh = directory.appendingPathComponent("fresh")
        try Data("viejo".utf8).write(to: stale)
        try Data("nuevo".utf8).write(to: fresh)
        let now = Date()
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-2 * TerminalSession.promptFileLifetime)],
            ofItemAtPath: stale.path)
        let removed = TerminalSession.sweepStalePromptFiles(in: directory, now: now)
        #expect(removed == 1)
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }

    @Test func sweepingAMissingFolderDoesNothing() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(TerminalSession.sweepStalePromptFiles(in: directory) == 0)
    }
}

struct ShellEscapingTests {
    @Test func plainPathsAreQuotedForTheShell() {
        #expect(VTSurfaceView.shellEscaped(path: "/Users/h/notas.txt") == "/Users/h/notas.txt")
        #expect(VTSurfaceView.shellEscaped(path: "/Users/h/Mis Datos/a'b.txt") == #"'/Users/h/Mis Datos/a'\''b.txt'"#)
    }

    @Test func controlCharactersNeverReachThePasteRaw() {
        let escaped = VTSurfaceView.shellEscaped(path: "/tmp/a\nb\tc\u{1}")
        #expect(escaped == #"$'/tmp/a\nb\tc\x01'"#)
        #expect(!escaped.unicodeScalars.contains { $0.value < 0x20 })
    }

    @Test func severalFilesAreSeparatedBySpaces() {
        let urls = [URL(fileURLWithPath: "/tmp/uno"), URL(fileURLWithPath: "/tmp/dos tres")]
        #expect(VTSurfaceView.shellEscaped(urls) == "/tmp/uno '/tmp/dos tres'")
    }

    @Test func foldersReportedByAnotherMachineAreIgnored() {
        let hosts: Set<String> = ["mac.local"]
        #expect(TerminalSession.isLocalReport("file://mac.lan/Users/h", hostNames: hosts))
        #expect(TerminalSession.isLocalReport("file:///Users/h", hostNames: hosts))
        #expect(TerminalSession.isLocalReport("kitty-shell-cwd://localhost/Users/h", hostNames: hosts))
        #expect(TerminalSession.isLocalReport("/tmp", hostNames: hosts))
        #expect(!TerminalSession.isLocalReport("file://servidor.example/home/h", hostNames: hosts))
    }
}
