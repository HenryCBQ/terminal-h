import Foundation
import Testing

@testable import TerminalViewers

struct FileRouteTests {
    private static let binary = Data([0x00, 0x01, 0x02, 0x03])
    private let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")

    private func external(app: URL?) -> ExternalFiles {
        ExternalFiles(defaultApp: { _ in app }, open: { _ in }, reveal: { _ in })
    }

    private func route(_ url: URL) -> FileRoute { FileRoute.of(url, using: external(app: preview)) }

    @Test(arguments: ["a.swift", "a.json", "a.md", "a.csv", "a.svg", "Makefile", "a.key", "correr.command"])
    func textStaysInTheViewer(name: String) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(route(try directory.file(name, text: "#!/bin/sh\nhola\n")) == .viewer)
    }

    @Test(arguments: ["a.xlsx", "a.xlsm"])
    func workbooksStayInTheViewer(name: String) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(route(try directory.file(name, data: Self.binary)) == .viewer)
    }

    @Test(arguments: ["a.png", "a.PDF", "a.mp4", "a.docx", "a.psd", "a.sqlite"])
    func otherDocumentsGoToTheirApp(name: String) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(route(try directory.file(name, data: Self.binary)) == .defaultApp)
    }

    @Test(arguments: ["a.zip", "a.dmg", "a.tar.gz", "a.pkg", "a.jar"])
    func archivesAndInstallersAreRevealed(name: String) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(route(try directory.file(name, data: Self.binary)) == .finder)
    }

    @Test func aPDFWithoutBinaryBytesIsNotText() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(route(try directory.file("a.pdf", text: "%PDF-1.4\n")) == .defaultApp)
    }

    @Test func theExecuteBitOnlyBlocksFilesThatCouldRun() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let photo = try directory.file("foto.png", data: Self.binary)
        let program = try directory.file("programa", data: Self.binary)
        for file in [photo, program] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        #expect(route(photo) == .defaultApp)
        #expect(route(program) == .finder)
    }

    @Test func aProgramCannotPassAsAnImage() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let disguised = try directory.file("foto.png", data: Data([0xCF, 0xFA, 0xED, 0xFE, 0x00]))
        let installer = try directory.file("instalar.pkg", data: Self.binary)
        let link = directory.url.appendingPathComponent("vacaciones.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: installer)
        #expect(route(disguised) == .finder)
        #expect(route(link) == .finder)
    }

    @Test func aFinderAliasIsRevealed() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let target = try directory.file("instalar.pkg", data: Self.binary)
        let alias = directory.url.appendingPathComponent("foto.png")
        let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(bookmark, to: alias)
        #expect(route(alias) == .finder)
    }

    @Test func withoutAnotherAppTheViewerExplains() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("a.numbers", data: Self.binary)
        #expect(FileRoute.of(file, using: external(app: nil)) == .viewer)
        #expect(FileRoute.of(file, using: external(app: Bundle.main.bundleURL)) == .viewer)
    }

    @Test func pipesAreNeverRead() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let pipe = directory.url.appendingPathComponent("tubo")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        #expect(route(pipe) == .viewer)
    }
}
