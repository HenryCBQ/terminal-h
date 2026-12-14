import Foundation
import SystemProbe
import Testing

@testable import TerminalPanels

struct FileSearchModelTests {
    private func model(_ paths: [String]) -> FileSearchModel {
        FileSearchModel(
            FileSearchSnapshot(
                files: paths.map { IndexedFile(relativePath: $0, isDirectory: !$0.contains(".")) }, isComplete: true))
    }

    @Test func prefersMatchesInTheFileName() {
        let search = model(["config/readme.md", "docs/configuracion.md", "src/app.swift"])
        let results = search.results(for: "config")
        #expect(results.first?.relativePath == "docs/configuracion.md")
        #expect(results.count == 2)
    }

    @Test func everyWordMustMatchAndAccentsAreFolded() {
        let search = model(["Sources/Código/Editor.swift", "Sources/Panels/Files.swift"])
        #expect(search.results(for: "codigo editor").map(\.relativePath) == ["Sources/Código/Editor.swift"])
        #expect(search.results(for: "   ").isEmpty)
    }

    @Test func shorterPathsWinTies() {
        let search = model(["a/b/c/main.swift", "main.swift"])
        #expect(search.results(for: "main.swift").first?.relativePath == "main.swift")
    }

    @Test func limitsTheNumberOfResults() {
        let search = model((0..<500).map { "f\($0).txt" })
        #expect(search.results(for: "f", limit: 10).count == 10)
    }

    @Test func folderHintKeepsTheEndOfLongFolders() {
        let file = IndexedFile(relativePath: String(repeating: "carpeta/", count: 6) + "x.txt", isDirectory: false)
        let hint = FileSearchModel.folderHint(for: file)
        #expect(hint.hasPrefix("…"))
        #expect(hint.count == FileSearchModel.folderHintLength)
        #expect(hint.hasSuffix("carpeta"))
    }
}
