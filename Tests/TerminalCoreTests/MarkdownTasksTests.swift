import Testing

@testable import TerminalCore

@Suite struct MarkdownTasksTests {
    @Test func findsTaskItemsWithTheirState() {
        let text = "# Lista\n- [ ] uno\n* [x] dos\n  + [X] tres\n> - [ ] citado\n"
        let marks = MarkdownTasks.marks(in: text)
        #expect(marks.map(\.isChecked) == [false, true, true, false])
        let units = Array(text.utf16)
        #expect(marks.map { units[$0.location] } == Array(" xX ".utf16))
        #expect(marks[0].toggledText == "x")
        #expect(marks[1].toggledText == " ")
    }

    @Test func ignoresFencedCodeOrderedListsAndLookalikes() {
        let text =
            "```\n- [ ] en código\n```\n1. [ ] ordenada\n- [] sin hueco\n- [ ]pegado\n-[ ] sin espacio\n- [ ] real\n"
        let marks = MarkdownTasks.marks(in: text)
        #expect(marks.count == 1)
        #expect(marks.first?.isChecked == false)
    }

    @Test func locationsAreUTF16Offsets() {
        let text = "😀\n- [ ] tarea"
        #expect(MarkdownTasks.marks(in: text).first?.location == 6)
    }

    @Test func aFenceClosesOnlyWithNothingAfterIt() {
        #expect(MarkdownTasks.marks(in: "```\n``` sh\n- [ ] no\n```\n- [ ] sí").count == 1)
        #expect(MarkdownTasks.marks(in: "``` a`b\n- [ ] sí").count == 1)
    }
}
