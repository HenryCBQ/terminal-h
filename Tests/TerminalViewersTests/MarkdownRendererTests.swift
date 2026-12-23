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
        let body = renderer.style.bodySize
        #expect(try font(in: output, at: "Uno").pointSize == body * 1.7)
        #expect(try font(in: output, at: "Dos").pointSize == body * 1.4)
        #expect(try font(in: output, at: "Tres").pointSize == body * 1.2)
        #expect(try font(in: output, at: "Tres").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try font(in: output, at: "Texto").pointSize == body)
    }

    @Test func htmlTagsAreHiddenAndTheirTextKept() {
        let output = renderer.render(
            "<details>\n<summary>Más</summary>\n\nTexto <b>fuerte</b> y a < b\n\n</details>\n\n<!-- nota -->\n\nFin")
        #expect(output.string == "Más\nTexto fuerte y a < b\nFin")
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

    private func cells(in text: NSAttributedString) -> [(
        text: String, block: NSTextTableBlock, style: NSParagraphStyle
    )] {
        var result: [(String, NSTextTableBlock, NSParagraphStyle)] = []
        let string = text.string as NSString
        var location = 0
        while location < string.length {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            if let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
                as? NSParagraphStyle,
                let block = style.textBlocks.first as? NSTextTableBlock
            {
                let body = string.substring(with: range).trimmingCharacters(in: .newlines)
                result.append((body, block, style))
            }
            location = NSMaxRange(range)
        }
        return result
    }

    @Test func tablesBecomeTextTablesWithOneParagraphPerCell() throws {
        let output = renderer.render(
            "Antes\n\n| Nombre | Edad |\n|---|--:|\n| Ana | 34 |\n| Bartolomé | 9 |\n\nDespués")
        let found = cells(in: output)
        #expect(found.map(\.text) == ["Nombre", "Edad", "Ana", "34", "Bartolomé", "9"])
        #expect(found.map(\.block.startingRow) == [0, 0, 1, 1, 2, 2])
        #expect(found.map(\.block.startingColumn) == [0, 1, 0, 1, 0, 1])
        let table = try #require(found.first?.block.table)
        #expect(table.numberOfColumns == 2)
        #expect(found.allSatisfy { $0.block.table === table })
        #expect(
            output.attribute(
                .markdownCodeBlock, at: (output.string as NSString).range(of: "Ana").location, effectiveRange: nil)
                == nil)
        #expect(try font(in: output, at: "Nombre").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try !font(in: output, at: "Ana").isFixedPitch)
        #expect(try !font(in: output, at: "Ana").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(found[0].block.backgroundColor != nil)
        #expect(found[2].block.backgroundColor == nil)
        #expect(found[2].block.width(for: .padding, edge: .minX) == renderer.style.cellPadding)
        #expect(found[2].block.width(for: .border, edge: .minX) == MarkdownStyle.cellBorder)
        #expect(output.string.hasPrefix("Antes\n") && output.string.hasSuffix("\nDespués"))
    }

    @Test func tableAlignmentComesFromTheSeparatorRow() {
        let found = cells(in: renderer.render("| a | b | c |\n|:--|:-:|--:|\n| 1 | 2 | 3 |\n"))
        #expect(found.map(\.style.alignment) == [.natural, .center, .right, .natural, .center, .right])
    }

    @Test func tableCellsKeepInlineMarkdownAndEscapedPipes() throws {
        let output = renderer.render(
            "| Clave | Valor |\n|---|---|\n| **negrita** y *cursiva* | `código` y [enlace](https://ejemplo.com) |\n| a \\| b | c |\n"
        )
        let found = cells(in: output)
        #expect(found.map(\.text) == ["Clave", "Valor", "negrita y cursiva", "código y enlace", "a | b", "c"])
        #expect(try font(in: output, at: "negrita").fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try font(in: output, at: "cursiva").fontDescriptor.symbolicTraits.contains(.italic))
        #expect(try font(in: output, at: "código").isFixedPitch)
        let link = (output.string as NSString).range(of: "enlace").location
        #expect(output.attribute(.link, at: link, effectiveRange: nil) as? URL == URL(string: "https://ejemplo.com"))
    }

    @Test func raggedRowsFillMissingCellsAndDropExtraOnes() {
        let found = cells(in: renderer.render("| a | b | c |\n|---|---|---|\n| 1 |\n| 1 | 2 | 3 | 4 |\n"))
        #expect(found.count == 9)
        #expect(found.map(\.text) == ["a", "b", "c", "1", "", "", "1", "2", "3"])
        #expect(found.map(\.block.startingColumn) == [0, 1, 2, 0, 1, 2, 0, 1, 2])
    }

    @Test func tableColumnsShareTheWidthByContent() {
        let wide = MarkdownTableLayout(
            rows: [["Id", "Descripción"], ["1", String(repeating: "texto largo ", count: 20)]], columnCount: 2,
            cellChrome: 13)
        #expect(abs(wide.columnPercentages.reduce(0, +) - 100) < 0.001)
        #expect(wide.columnPercentages[1] > wide.columnPercentages[0] * 2)
        #expect(wide.columnPercentages[0] > 15)
        #expect(wide.naturalWidth > 820)
        let narrow = MarkdownTableLayout(
            rows: [["Servicio", "Puerto"], ["API", "8080"]], columnCount: 2, cellChrome: 13)
        #expect(narrow.naturalWidth < 300)
        let words = MarkdownTableLayout(
            rows: [["Preproducción", String(repeating: "a ", count: 60), String(repeating: "b ", count: 60)]],
            columnCount: 3, cellChrome: 13)
        #expect(words.columnPercentages[0] > 15)
        #expect(MarkdownTableLayout(rows: [], columnCount: 0, cellChrome: 13).columnPercentages.isEmpty)
    }

    @Test func listsGetSpaceBeforeTheNextBlock() throws {
        let output = renderer.render("- uno\n- dos\n\nDespués")
        let last = (output.string as NSString).range(of: "dos").location
        let style = try #require(output.attribute(.paragraphStyle, at: last, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.paragraphSpacing >= renderer.style.blockSpacing)
        let first = try #require(output.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(first.paragraphSpacing < renderer.style.blockSpacing)
    }

    @Test func taskListsShowCheckboxes() {
        let output = renderer.render("- [ ] pendiente\n- [x] hecho\n- normal [ ] no\n")
        #expect(output.string == "☐\tpendiente\n☑\thecho\n•\tnormal [ ] no")
    }

    @Test func orderedListsKeepTheirStartAndHangingIndent() throws {
        let output = renderer.render("3. tres con un texto\n4. cuatro\n   1. interior\n")
        #expect(output.string == "3.\ttres con un texto\n4.\tcuatro\n1.\tinterior")
        let style = try #require(output.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.tabStops.first?.location == style.headIndent)
        #expect(style.firstLineHeadIndent < style.headIndent)
    }

    @Test func quotesAreMutedAndCodeWrapsByWord() throws {
        let output = renderer.render("> citado\n\n```\nuna línea larga\n```\n")
        let quote = (output.string as NSString).range(of: "citado").location
        #expect(output.attribute(.foregroundColor, at: quote, effectiveRange: nil) as? NSColor == renderer.style.muted)
        let code = (output.string as NSString).range(of: "una").location
        let style = try #require(output.attribute(.paragraphStyle, at: code, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.lineBreakMode == .byWordWrapping)
    }

    @Test func localImagesResolveRelativeToTheDocument() throws {
        let document = URL(fileURLWithPath: "/tmp/docs/guia.md")
        let relative = try #require(URL(string: "img/a.png"))
        let remote = try #require(URL(string: "https://ejemplo.com/a.png"))
        #expect(MarkdownRenderer.localFile(relative, relativeTo: document)?.path == "/tmp/docs/img/a.png")
        #expect(MarkdownRenderer.localFile(remote, relativeTo: document) == nil)
        #expect(MarkdownRenderer.localFile(relative, relativeTo: nil) == nil)
    }

    @Test func smallLocalImagesBecomeAttachments() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        _ = try directory.file("logo.png", data: png)
        let document = directory.url.appendingPathComponent("guia.md")
        let local = MarkdownRenderer(style: renderer.style, documentURL: document)
            .render("Mira ![logo](logo.png) y ![remota](https://ejemplo.com/x.png)")
        let attachment = local.attribute(.attachment, at: 5, effectiveRange: nil) as? NSTextAttachment
        #expect(attachment?.bounds.size == NSSize(width: 4, height: 2))
        #expect(local.string.hasSuffix("[imagen: remota]"))
    }

    @Test func twoThousandLinesRenderQuickly() {
        var lines: [String] = []
        for section in 0..<100 {
            lines += [
                "## Sección \(section)", "", "Párrafo con **negrita**, `código` y [enlace](https://ejemplo.com).", "",
                "- uno", "- dos", "  - interior", "", "| a | b | c |", "|---|:-:|--:|", "| 1 | texto largo | 3 |",
                "| 4 | 5 | 6 |", "", "```swift", "let x = \(section)", "```", "", "> cita", "", "---",
            ]
        }
        let source = lines.joined(separator: "\n")
        let clock = ContinuousClock()
        let elapsed = clock.measure { _ = renderer.render(source) }
        print("markdown 2000 lines rendered in \(elapsed)")
        #expect(elapsed < .milliseconds(400))
    }

    @Test func headingsCarryUniqueAnchors() throws {
        let output = renderer.render("# Uso\n\ntexto\n\n## Uso\n\n## Cómo medir")
        let uso = try #require(MarkdownRenderer.anchorLocation("uso", in: output))
        let second = try #require(MarkdownRenderer.anchorLocation("uso-1", in: output))
        let measure = try #require(MarkdownRenderer.anchorLocation("cómo-medir", in: output))
        #expect(uso == 0)
        #expect(second > uso)
        #expect(measure > second)
        #expect(MarkdownRenderer.anchorLocation("Cómo medir", in: output) == measure)
        #expect(MarkdownRenderer.anchorLocation("nada", in: output) == nil)
    }
}
