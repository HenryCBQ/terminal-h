import Testing

@testable import TerminalCore

struct MarkdownOutlineTests {
    @Test func headingsAreListedWithLevelAndLine() {
        let source = "# Uno\n\ntexto\n\n## Dos ##\n### \n#sin-espacio\n####### siete\n"
        #expect(
            MarkdownOutline.headings(in: source) == [
                MarkdownHeading(level: 1, title: "Uno", line: 1),
                MarkdownHeading(level: 2, title: "Dos", line: 5),
            ])
    }

    @Test func fencedCodeIsNotAHeading() {
        let source = "```sh\n# comentario\n```\n~~~\n# otro\n~~~\n    # sangrado\n# Real\n"
        #expect(MarkdownOutline.headings(in: source) == [MarkdownHeading(level: 1, title: "Real", line: 8)])
    }
}
