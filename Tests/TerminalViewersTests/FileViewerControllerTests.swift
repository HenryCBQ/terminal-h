import AppKit
import TerminalCore
import Testing

@testable import TerminalViewers

@MainActor
struct FileViewerControllerTests {
    private let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func loaded(_ controller: FileViewerController) async throws {
        _ = controller.view
        try await waitUntil { controller.kindDescription != ViewerCopy.loading }
    }

    @Test func codeFilesDescribeLanguageAndLines() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("main.swift", text: "import Foundation\nprint(1)\nlet x = 2\n")
        let controller = FileViewerController(url: file, line: 2, palette: .midnight, font: font)
        try await loaded(controller)
        #expect(controller.displayName == "main.swift")
        #expect(controller.kindDescription == "Swift · 3 líneas")
        #expect(!controller.hasUnsavedChanges)
        #expect(controller.save())
    }

    @Test func invalidJSONReportsItsLine() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("datos.json", text: "{\n  \"a\": 1,\n  \"b\" 2\n}\n")
        let controller = FileViewerController(url: file, line: nil, palette: .paper, font: font)
        try await loaded(controller)
        try await waitUntil { controller.kindDescription != "JSON válido" }
        #expect(controller.kindDescription == "JSON con error en la línea 3")
    }

    @Test func binaryFilesAreNotShown() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("programa", data: Data([0x7F, 0x45, 0x00, 0x01]))
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font)
        try await loaded(controller)
        #expect(controller.kindDescription == "Archivo binario · 4 bytes")
    }

    @Test func csvLoadsInTheBackground() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("datos.csv", text: "a,b,c\n1,2,3\n4,5,6\n")
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font)
        var changes = 0
        controller.onStateChange = { changes += 1 }
        _ = controller.view
        try await waitUntil { controller.kindDescription != ViewerCopy.loading }
        #expect(controller.kindDescription == "CSV · 2 filas × 3 columnas")
        #expect(changes > 0)
    }

    @Test func diskChangesReloadCleanViewers() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("notas.txt", text: "uno\n")
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font)
        try await loaded(controller)
        #expect(controller.kindDescription == "Texto · 1 línea")
        try Data("uno\ndos\ntres\n".utf8).write(to: file)
        try await waitUntil { controller.kindDescription != "Texto · 1 línea" }
        #expect(controller.kindDescription == "Texto · 3 líneas")
        controller.apply(palette: .paper)
        controller.apply(font: .monospacedSystemFont(ofSize: 15, weight: .regular))
    }

    @Test func missingFilesShowAMessage() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let controller = FileViewerController(
            url: directory.url.appendingPathComponent("no-existe.txt"), line: nil, palette: .midnight, font: font)
        try await loaded(controller)
        #expect(controller.kindDescription == "—")
    }

    @Test func textLoadsOffTheMainThread() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("notas.txt", text: "uno\n")
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font)
        _ = controller.view
        #expect(controller.kindDescription == ViewerCopy.loading)
    }

    @Test func savingThroughASymlinkKeepsTheLink() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let target = try directory.file("real.txt", text: "uno\n")
        let link = directory.url.appendingPathComponent("enlace.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let controller = FileViewerController(url: link, line: nil, palette: .midnight, font: font)
        try await loaded(controller)
        try FileManager.default.removeItem(at: target)
        #expect(controller.save())
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(try String(contentsOf: target, encoding: .utf8) == "uno\n")
    }

    @Test func appendedCSVReloadsWithoutBlockingAndCoalesces() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("log.csv", text: "a,b\n1,2\n")
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font)
        try await loaded(controller)
        #expect(controller.kindDescription == "CSV · 1 fila × 2 columnas")
        let handle = try FileHandle(forWritingTo: file)
        for row in 2...6 {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\(row),\(row)\n".utf8))
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        try handle.close()
        try await waitUntil { controller.kindDescription == "CSV · 6 filas × 2 columnas" }
        #expect(controller.kindDescription == "CSV · 6 filas × 2 columnas")
    }
}
