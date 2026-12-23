import Testing

@testable import TerminalCore

struct PromptTextTests {
    @Test func parsesColorsAndBold() {
        let runs = PromptText.parse("\u{1B}[1;36mtroncal\u{1B}[0m on \u{1B}[38;5;141mmain\u{1B}[38;2;255;0;16m!")
        #expect(
            runs == [
                PromptRun(text: "troncal", color: .indexed(6), bold: true),
                PromptRun(text: " on "),
                PromptRun(text: "main", color: .indexed(141)),
                PromptRun(text: "!", color: .rgb(0xFF0010)),
            ])
    }

    @Test func dropsTheTrailingMarkerLineOfATwoLinePrompt() {
        let rendered = "\u{1B}[36m~\u{1B}[0m is 📦 v1.0.0 \n\u{1B}[1;32m❯\u{1B}[0m "
        let text = PromptText.context(from: rendered).map(\.text).joined()
        #expect(text == "~ is 📦 v1.0.0")
    }

    @Test func characterSetDesignatorsAreSkipped() {
        #expect(PromptText.parse("\u{1B}(Bhola\u{1B}[m").map(\.text).joined() == "hola")
    }

    @Test func singleLinePromptKeepsItsText() {
        let text = PromptText.context(from: "%~ /Users/me % ").map(\.text).joined()
        #expect(text == "%~ /Users/me %")
    }

    @Test func markerOnlyPromptHasNoContext() {
        #expect(PromptText.context(from: "\u{1B}[32m❯\u{1B}[0m ").isEmpty)
        #expect(PromptText.context(from: "").isEmpty)
    }

    @Test func ignoresOscSequencesAndCarriageReturns() {
        let text = PromptText.parse("\u{1B}]133;A\u{07}dir\r\n\u{1B}]0;title\u{1B}\\x").map(\.text).joined()
        #expect(text == "dir\nx")
    }

    @Test func backgroundColorsAreSkipped() {
        let runs = PromptText.parse("\u{1B}[48;5;236;31mred")
        #expect(runs == [PromptRun(text: "red", color: .indexed(1))])
    }
}

struct PromptBranchTests {
    private func replaced(_ texts: [String], _ old: String, _ new: String) -> [String] {
        PromptText.replacing(branch: old, with: new, in: texts.map { PromptRun(text: $0, bold: true) }).map(\.text)
    }

    @Test func replacesTheBranchAndKeepsTheRest() {
        #expect(replaced(["repo", " on ", "\u{E0A0} main ", "[!]"], "main", "feat/x")[2] == "\u{E0A0} feat/x ")
    }

    @Test func prefersTheBranchOverAFolderWithTheSameName() {
        #expect(replaced(["main", " on ", "main"], "main", "dos") == ["main", " on ", "dos"])
    }

    @Test func ignoresPartialNamesAndPromptsAlreadyUpdated() {
        #expect(replaced(["main-old"], "main", "dos") == ["main-old"])
        #expect(replaced(["main", " on ", "dos"], "main", "dos") == ["main", " on ", "dos"])
    }
}
