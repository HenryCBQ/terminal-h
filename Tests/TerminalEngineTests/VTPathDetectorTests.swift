import Foundation
import Testing

@testable import TerminalEngine

struct VTPathDetectorTests {
    private func candidate(_ text: String, at column: Int) -> VTPathCandidate? {
        VTPathDetector.candidate(in: text, columns: Array(0..<text.utf16.count), column: column)
    }

    @Test func findsARelativePathWithALineNumber() {
        let found = candidate("error at Sources/App/Main.swift:42:7: missing", at: 12)
        #expect(found == VTPathCandidate(path: "Sources/App/Main.swift", line: 42))
    }

    @Test func findsABareFileNameWithAnExtension() {
        #expect(candidate("cat datos.csv", at: 6) == VTPathCandidate(path: "datos.csv", line: nil))
    }

    @Test func ignoresPlainWords() {
        #expect(candidate("hola mundo", at: 2) == VTPathCandidate(path: "hola", line: nil))
        let bare = VTPathCandidate(path: "Makefile", line: nil)
        #expect(VTPathDetector.resolve(bare, workingDirectory: "/tmp/y", fileExists: { _ in false }) == nil)
        #expect(
            VTPathDetector.resolve(bare, workingDirectory: "/tmp/y", fileExists: { $0 == "/tmp/y/Makefile" })
                == URL(fileURLWithPath: "/tmp/y/Makefile"))
    }

    @Test func trimsTrailingPunctuation() {
        #expect(candidate("mira (./notas.md).", at: 8) == VTPathCandidate(path: "./notas.md", line: nil))
    }

    @Test func resolvesAgainstTheWorkingDirectoryOnlyWhenTheFileExists() throws {
        let candidate = VTPathCandidate(path: "a/b.txt", line: 3)
        let url = try #require(
            VTPathDetector.resolve(candidate, workingDirectory: "/tmp/x", fileExists: { $0 == "/tmp/x/a/b.txt" }))
        let link = VTFileLink(url: url)
        #expect(link.file.path == "/tmp/x/a/b.txt")
        #expect(link.line == 3)
        #expect(VTPathDetector.resolve(candidate, workingDirectory: "/tmp/y", fileExists: { _ in false }) == nil)
    }

    @Test func aFileURLWithoutAFragmentHasNoLine() {
        #expect(VTFileLink(url: URL(fileURLWithPath: "/tmp/a.txt")).line == nil)
    }
}
