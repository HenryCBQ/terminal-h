import Foundation
import Testing

@testable import TerminalCore

struct MarkdownLinkTests {
    private let document = URL(fileURLWithPath: "/proyecto/docs/README.md")

    private func target(_ text: String) throws -> MarkdownLinkTarget {
        MarkdownLink.target(of: try #require(URL(string: text)), document: document)
    }

    @Test func webAndMailLinksOpenOutside() throws {
        #expect(try target("https://example.com") == .web(URL(string: "https://example.com")!))
        #expect(try target("mailto:a@b.c") == .web(URL(string: "mailto:a@b.c")!))
    }

    @Test func otherSchemesAreRejected() throws {
        #expect(try target("javascript:alert(1)") == .unsupported)
        #expect(try target("vscode://file/x") == .unsupported)
    }

    @Test func relativeMarkdownResolvesAgainstTheDocument() throws {
        #expect(try target("uso.md") == .file(URL(fileURLWithPath: "/proyecto/docs/uso.md"), anchor: nil))
        #expect(
            try target("../AGENTS.md#routes") == .file(URL(fileURLWithPath: "/proyecto/AGENTS.md"), anchor: "routes"))
        #expect(
            try target("./setup/a%20b.md") == .file(URL(fileURLWithPath: "/proyecto/docs/setup/a b.md"), anchor: nil))
    }

    @Test func absoluteAndFileLinks() throws {
        #expect(try target("/etc/hosts") == .file(URL(fileURLWithPath: "/etc/hosts"), anchor: nil))
        #expect(try target("file:///tmp/x.md#uno") == .file(URL(fileURLWithPath: "/tmp/x.md"), anchor: "uno"))
    }

    @Test func fragmentOnlyIsAnAnchor() throws {
        #expect(try target("#instalación") == .anchor("instalación"))
        #expect(try target("#instalaci%C3%B3n") == .anchor("instalación"))
    }

    @Test func relativeWithoutDocumentIsUnsupported() throws {
        #expect(MarkdownLink.target(of: URL(string: "uso.md")!, document: nil) == .unsupported)
    }

    @Test func slugsFollowGitHub() {
        #expect(MarkdownLink.slug("Cómo medir") == "cómo-medir")
        #expect(MarkdownLink.slug("Fase B — Arquitectura (hecha)") == "fase-b--arquitectura-hecha")
        #expect(MarkdownLink.slug("`make verify` y snake_case") == "make-verify-y-snake_case")
        #expect(MarkdownLink.uniqueSlugs(["Uso", "Uso", "Uso"]) == ["uso", "uso-1", "uso-2"])
    }
}
