import Foundation
import Testing

@testable import TerminalCore

struct MultiCursorTests {
    private func apply(_ result: MultiCursorResult, to text: String) -> String {
        (text as NSString).replacingEdits(result.edits) as String
    }

    @Test func typingInsertsAtEveryCursorAndShiftsTheRest() {
        let text = "uno\ndos\ntres"
        let cursors = [TextCursor(at: 0), TextCursor(at: 4), TextCursor(at: 8)]
        let result = MultiCursor.insert("- ", at: cursors)
        #expect(apply(result, to: text) == "- uno\n- dos\n- tres")
        #expect(result.cursors == [TextCursor(at: 2), TextCursor(at: 8), TextCursor(at: 14)])
    }

    @Test func typingReplacesSelections() {
        let text = "foo bar foo"
        let cursors = [
            TextCursor(selecting: NSRange(location: 0, length: 3)),
            TextCursor(selecting: NSRange(location: 8, length: 3)),
        ]
        let result = MultiCursor.insert("baz!", at: cursors)
        #expect(apply(result, to: text) == "baz! bar baz!")
        #expect(result.cursors == [TextCursor(at: 4), TextCursor(at: 13)])
    }

    @Test func deleteBackwardRemovesOneComposedCharacterPerCursor() {
        let text = "añb\nñ👍c"
        let source = text as NSString
        let cursors = [TextCursor(at: 2), TextCursor(at: source.length - 1)]
        let result = MultiCursor.deleteBackward(cursors, in: source)
        #expect(apply(result, to: text) == "ab\nñc")
        #expect(result.cursors == [TextCursor(at: 1), TextCursor(at: 4)])
    }

    @Test func deleteBackwardAtTheStartDoesNothingForThatCursor() {
        let text = "ab\ncd"
        let result = MultiCursor.deleteBackward([TextCursor(at: 0), TextCursor(at: 4)], in: text as NSString)
        #expect(apply(result, to: text) == "ab\nd")
        #expect(result.cursors == [TextCursor(at: 0), TextCursor(at: 3)])
    }

    @Test func deleteByWordStopsAtTheWordStart() {
        let text = "let alpha = 1\nlet beta = 2"
        let source = text as NSString
        let result = MultiCursor.deleteBackward(
            [TextCursor(at: 9), TextCursor(at: 22)], in: source, byWord: true)
        #expect(apply(result, to: text) == "let  = 1\nlet  = 2")
    }

    @Test func pastingAsManyLinesAsCursorsDistributesThem() {
        #expect(MultiCursor.pieces(forPasting: "a\nb\nc\n", cursorCount: 3) == ["a", "b", "c"])
        #expect(MultiCursor.pieces(forPasting: "a\nb", cursorCount: 3) == ["a\nb", "a\nb", "a\nb"])
    }

    @Test func movingKeepsTheColumnAndClampsToShortLines() {
        let text = "abcdef\nab\nabcdef" as NSString
        let down = MultiCursor.move([TextCursor(at: 5)], .down, extending: false, in: text)
        #expect(down == [TextCursor(at: 9)])
        let further = MultiCursor.move(down, .down, extending: false, in: text)
        #expect(further == [TextCursor(at: 12)])
    }

    @Test func movingCollapsesAndMergesCursorsThatMeet() {
        let text = "ab\ncd" as NSString
        let merged = MultiCursor.move([TextCursor(at: 0), TextCursor(at: 1)], .left, extending: false, in: text)
        #expect(merged == [TextCursor(at: 0)])
        let selection = TextCursor(selecting: NSRange(location: 1, length: 3))
        #expect(MultiCursor.move([selection], .right, extending: false, in: text) == [TextCursor(at: 4)])
    }

    @Test func extendingMovesOnlyTheHead() {
        let text = "hola mundo" as NSString
        let result = MultiCursor.move([TextCursor(at: 0)], .wordRight, extending: true, in: text)
        #expect(result == [TextCursor(anchor: 0, head: 4)])
        #expect(MultiCursor.move(result, .lineEnd, extending: true, in: text) == [TextCursor(anchor: 0, head: 10)])
    }

    @Test func addingACursorBelowUsesTheLowestCursor() {
        let text = "uno\ndos\ntres" as NSString
        let two = MultiCursor.addingVertical([TextCursor(at: 1)], down: true, in: text)
        #expect(two == [TextCursor(at: 1), TextCursor(at: 5)])
        let three = MultiCursor.addingVertical(two, down: true, in: text)
        #expect(three.count == 3)
        #expect(MultiCursor.addingVertical(three, down: true, in: text) == three)
        #expect(MultiCursor.addingVertical(two, down: false, in: text) == two)
    }

    @Test func nextOccurrenceWrapsAndSkipsSelectedOnes() {
        let text = "foo x foo y foo" as NSString
        let first = NSRange(location: 0, length: 3)
        let second = MultiCursor.nextOccurrence(of: "foo", after: 3, in: text, skipping: [first])
        #expect(second == NSRange(location: 6, length: 3))
        let wrapped = MultiCursor.nextOccurrence(
            of: "foo", after: 15, in: text,
            skipping: [NSRange(location: 6, length: 3), NSRange(location: 12, length: 3)])
        #expect(wrapped == first)
        #expect(MultiCursor.occurrences(of: "foo", in: text).count == 3)
    }

    @Test func wordRangeFindsTheWordAroundTheCaret() {
        let text = "let año_2 = x" as NSString
        #expect(MultiCursor.wordRange(at: 6, in: text) == NSRange(location: 4, length: 5))
        #expect(MultiCursor.wordRange(at: 10, in: text) == nil)
    }

    @Test func deletingLinesRemovesEveryTouchedLineOnce() {
        let text = "uno\ndos\ntres\ncuatro"
        let source = text as NSString
        let result = MultiCursor.lineEdits(
            deletingLinesOf: [TextCursor(at: 1), TextCursor(selecting: NSRange(location: 2, length: 4))], in: source)
        #expect(apply(result, to: text) == "tres\ncuatro")
        #expect(result.cursors == [TextCursor(at: 0)])
        let last = MultiCursor.lineEdits(deletingLinesOf: [TextCursor(at: 15)], in: source)
        #expect(apply(last, to: text) == "uno\ndos\ntres")
        #expect(last.cursors == [TextCursor(at: 8)])
    }

    @Test func aSelectionEndingAtALineStartDoesNotTakeTheNextLine() {
        let text = "uno\ndos\ntres"
        let result = MultiCursor.lineEdits(
            deletingLinesOf: [TextCursor(selecting: NSRange(location: 0, length: 4))], in: text as NSString)
        #expect(apply(result, to: text) == "dos\ntres")
    }

    @Test func normalizingMergesOverlapsAndDuplicates() {
        let merged = MultiCursor.normalized([
            TextCursor(at: 5), TextCursor(selecting: NSRange(location: 0, length: 3)), TextCursor(at: 5),
            TextCursor(selecting: NSRange(location: 2, length: 2)),
        ])
        #expect(merged == [TextCursor(anchor: 0, head: 4), TextCursor(at: 5)])
    }
}
