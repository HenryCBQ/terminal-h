import AppKit
import TerminalCore
import Testing

@testable import TerminalViewers

struct MarkdownRendererTests {
    private let renderer = MarkdownRenderer(
        style: MarkdownStyle(
            theme: ViewerTheme(palette: .midnight, font: .monospacedSystemFont(ofSize: 13, weight: .regular))))

    private func font(in text: NSAttributedString, at substring: String) throws -> NSFont {
        let range = (text.string as NSString).range(of: substring)
        try #require(range.location != NSNotFound)
        return try #require(text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)
    }

    @Test func headingsAreScaledAndBold() throws {
        let output = renderer.render("# Uno\n\n## Dos\n\n### Tres\n\nTexto")
        #expect(output.string == "Uno\nDos\nTres\nTexto")
        let body = MarkdownStyle.bodySize
        #expect(try font(in: output, at: "Uno").pointSize == body * 1.7)
        #expect(try font(in: output, at: "Dos").pointSize == body * 1.4)
        #expect(try font(in: output, at: "Tres").pointSize == body * 1.2)
        #expect(try font(in: output, at: "Tres").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try font(in: output, at: "Texto").pointSize == body)
    }

    @Test func listsGetBulletsNumbersAndNesting() throws {
        let output = renderer.render("- a\n- b\n  - interior\n\n1. uno\n2. dos\n")
        #expect(output.string == "•\ta\n•\tb\n◦\tinterior\n1.\tuno\n2.\tdos")
        let outer = (output.string as NSString).range(of: "•\ta")
        let inner = (output.string as NSString).range(of: "◦\tinterior")
        let outerStyle = try #require(
            output.attribute(.paragraphStyle, at: outer.location, effectiveRange: nil) as? NSParagraphStyle)
        let innerStyle = try #require(
            output.attribute(.paragraphStyle, at: inner.location, effectiveRange: nil) as? NSParagraphStyle)
        #expect(innerStyle.headIndent > outerStyle.headIndent)
        #expect(outerStyle.firstLineHeadIndent < outerStyle.headIndent)
    }

    @Test func continuationParagraphsInAListItemHaveNoSecondMarker() {
        let output = renderer.render("- primero\n\n  segundo párrafo\n")
        #expect(output.string == "•\tprimero\nsegundo párrafo")
    }

    @Test func fencedCodeIsMonospacedHighlightedAndMarked() throws {
        let output = renderer.render("```swift\nlet x = 1\n```\n")
        #expect(output.string == "let x = 1")
        #expect(try font(in: output, at: "let").isFixedPitch)
        #expect(output.attribute(.markdownCodeBlock, at: 0, effectiveRange: nil) as? Bool == true)
        let keyword = output.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let name = output.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor
        #expect(keyword != nil && keyword != name)
    }

    @Test func fenceInfoMapsToLanguages() {
        #expect(MarkdownRenderer.language(forFence: "bash") == .shell)
        #expect(MarkdownRenderer.language(forFence: "py title=x") == .python)
        #expect(MarkdownRenderer.language(forFence: "json") == .json)
        #expect(MarkdownRenderer.language(forFence: "yml") == .yaml)
        #expect(MarkdownRenderer.language(forFence: nil) == .plain)
        #expect(MarkdownRenderer.language(forFence: "desconocido") == .plain)
    }

    @Test func inlineStylesLinksAndImages() throws {
        let output = renderer.render(
            "Hay **negrita**, *cursiva*, `código` y [enlace](https://ejemplo.com) ![logo](a.png)")
        #expect(output.string == "Hay negrita, cursiva, código y enlace [imagen: logo]")
        #expect(try font(in: output, at: "negrita").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try font(in: output, at: "cursiva").fontDescriptor.symbolicTraits.contains(.italic))
        #expect(try font(in: output, at: "código").isFixedPitch)
        let codeLocation = (output.string as NSString).range(of: "código").location
        #expect(output.attribute(.backgroundColor, at: codeLocation, effectiveRange: nil) != nil)
        let linkLocation = (output.string as NSString).range(of: "enlace").location
        #expect(
            output.attribute(.link, at: linkLocation, effectiveRange: nil) as? URL == URL(string: "https://ejemplo.com")
        )
    }

    @Test func quotesAndRulesAreMarkedForDrawing() {
        let output = renderer.render("> citado\n\n---\n\nfin")
        let quote = (output.string as NSString).range(of: "citado")
        #expect(output.attribute(.markdownQuote, at: quote.location, effectiveRange: nil) as? Int == 1)
        let ruleLocation = (output.string as NSString).range(of: "\u{00A0}").location
        #expect(output.attribute(.markdownRule, at: ruleLocation, effectiveRange: nil) as? Bool == true)
    }

    @Test func tablesBecomeAlignedMonospacedGrids() throws {
        let output = renderer.render("| Nombre | Edad |\n|---|--:|\n| Ana | 34 |\n| Bartolomé | 9 |\n")
        #expect(output.string == "Nombre    │ Edad\n──────────┼─────\nAna       │   34\nBartolomé │    9")
        #expect(try font(in: output, at: "Nombre").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try font(in: output, at: "Ana").isFixedPitch)
    }

    @Test func tableLayoutPadsByAlignment() {
        let lines = MarkdownTableLayout.lines(
            rows: [["a", "b", "c"], ["largo", "x", "yy"]], alignments: [.left, .center, .right])
        #expect(lines == ["a     │ b │  c", "──────┼───┼───", "largo │ x │ yy"])
    }
}
