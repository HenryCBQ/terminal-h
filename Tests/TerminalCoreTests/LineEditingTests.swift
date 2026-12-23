import Foundation
import Testing

@testable import TerminalCore

struct LineEditingTests {
    private func apply(_ result: MultiCursorResult, to text: String) -> String {
        (text as NSString).replacingEdits(result.edits) as String
    }

    @Test func indentStyleFollowsTheDocument() {
        #expect(IndentStyle.detect(in: "a\n\tb\n\t\tc\n") == .tabs)
        #expect(IndentStyle.detect(in: "a:\n  b:\n    c: 1\n") == .spaces(2))
        #expect(IndentStyle.detect(in: "func a() {\n    b()\n}\n") == .spaces(4))
        #expect(IndentStyle.detect(in: "sin sangría\n") == .spaces(4))
    }

    @Test func tabInsertsSpacesUpToTheNextStop() {
        let text = "ab\ncd"
        let result = LineEditing.tab([TextCursor(at: 1)], style: .spaces(4), in: text as NSString)
        #expect(apply(result, to: text) == "a   b\ncd")
        #expect(result.cursors == [TextCursor(at: 4)])
        let tabbed = LineEditing.tab([TextCursor(at: 1)], style: .tabs, in: text as NSString)
        #expect(apply(tabbed, to: text) == "a\tb\ncd")
    }

    @Test func tabOverSeveralLinesIndentsThemAndKeepsTheSelection() {
        let text = "uno\n\ndos\ntres"
        let result = LineEditing.tab(
            [TextCursor(anchor: 0, head: 8)], style: .spaces(2), in: text as NSString)
        #expect(apply(result, to: text) == "  uno\n\n  dos\ntres")
        #expect(result.cursors == [TextCursor(anchor: 0, head: 12)])
    }

    @Test func outdentRemovesOneLevelPerLine() {
        let text = "    uno\n  dos\n\ttres\ncuatro"
        let result = LineEditing.outdent(
            [TextCursor(anchor: 6, head: text.utf16.count)], style: .spaces(4), in: text as NSString)
        #expect(apply(result, to: text) == "uno\ndos\ntres\ncuatro")
        #expect(result.cursors == [TextCursor(anchor: 2, head: 19)])
    }

    @Test func newlineKeepsTheIndentationAndDeepensAfterAnOpener() {
        let text = "  if x {"
        let result = LineEditing.newline([TextCursor(at: 8)], style: .spaces(2), in: text as NSString)
        #expect(apply(result, to: text) == "  if x {\n    ")
        #expect(result.cursors == [TextCursor(at: 13)])
        let plain = "\tvalor"
        let kept = LineEditing.newline([TextCursor(at: 6)], style: .tabs, in: plain as NSString)
        #expect(apply(kept, to: plain) == "\tvalor\n\t")
        let middle = "    abc"
        let split = LineEditing.newline([TextCursor(at: 2)], style: .spaces(4), in: middle as NSString)
        #expect(apply(split, to: middle) == "  \n    abc")
    }

    @Test func commentToggleAddsAtTheShallowestIndentAndRemovesAgain() {
        let text = "  a()\n\n    b()\n"
        let cursors = [TextCursor(anchor: 0, head: text.utf16.count)]
        let added = LineEditing.toggleComment(cursors, prefix: "//", in: text as NSString)
        let commented = apply(added, to: text)
        #expect(commented == "  // a()\n\n  //   b()\n")
        let removed = LineEditing.toggleComment(
            [TextCursor(anchor: 0, head: commented.utf16.count)], prefix: "//", in: commented as NSString)
        #expect(apply(removed, to: commented) == text)
    }

    @Test func commentToggleOnABlankLineStartsAComment() {
        let result = LineEditing.toggleComment([TextCursor(at: 0)], prefix: "#", in: "")
        #expect(apply(result, to: "") == "# ")
        #expect(result.cursors == [TextCursor(at: 2)])
    }

    @Test func linesMoveDownAndUpWithTheirCursor() throws {
        let text = "uno\ndos\ntres"
        let down = try #require(LineEditing.moveLines([TextCursor(at: 1)], down: true, in: text as NSString))
        #expect(apply(down, to: text) == "dos\nuno\ntres")
        #expect(down.cursors == [TextCursor(at: 5)])
        let toLast = try #require(LineEditing.moveLines([TextCursor(at: 5)], down: true, in: text as NSString))
        #expect(apply(toLast, to: text) == "uno\ntres\ndos")
        #expect(toLast.cursors == [TextCursor(at: 10)])
        let up = try #require(LineEditing.moveLines([TextCursor(at: 10)], down: false, in: text as NSString))
        #expect(apply(up, to: text) == "uno\ntres\ndos")
        #expect(up.cursors == [TextCursor(at: 6)])
        #expect(LineEditing.moveLines([TextCursor(at: 0)], down: false, in: text as NSString) == nil)
        #expect(LineEditing.moveLines([TextCursor(at: 9)], down: true, in: text as NSString) == nil)
    }

    @Test func linesAreDuplicatedBelow() {
        let text = "uno\ndos"
        let first = LineEditing.duplicateLines([TextCursor(at: 2)], in: text as NSString)
        #expect(apply(first, to: text) == "uno\nuno\ndos")
        #expect(first.cursors == [TextCursor(at: 6)])
        let last = LineEditing.duplicateLines([TextCursor(at: 5)], in: text as NSString)
        #expect(apply(last, to: text) == "uno\ndos\ndos")
        #expect(last.cursors == [TextCursor(at: 9)])
    }

    @Test func bracketsCloseWrapAndStepOver() throws {
        let opened = try #require(
            LineEditing.pairing(typing: "(", at: TextCursor(at: 3), pendingClosers: 0, pairsQuotes: true, in: "foo"))
        #expect(apply(opened.result, to: "foo") == "foo()")
        #expect(opened.result.cursors == [TextCursor(at: 4)])
        #expect(opened.pendingClosers == 1)
        let stepped = try #require(
            LineEditing.pairing(typing: ")", at: TextCursor(at: 4), pendingClosers: 1, pairsQuotes: true, in: "foo()"))
        #expect(stepped.result.edits.isEmpty)
        #expect(stepped.result.cursors == [TextCursor(at: 5)])
        #expect(
            LineEditing.pairing(typing: ")", at: TextCursor(at: 4), pendingClosers: 0, pairsQuotes: true, in: "foo()")
                == nil)
        let wrapped = try #require(
            LineEditing.pairing(
                typing: "\"", at: TextCursor(anchor: 0, head: 3), pendingClosers: 0, pairsQuotes: false, in: "foo"))
        #expect(apply(wrapped.result, to: "foo") == "\"foo\"")
        #expect(wrapped.result.cursors == [TextCursor(anchor: 1, head: 4)])
    }

    @Test func pairingStaysOutOfTheWayInsideWords() {
        #expect(
            LineEditing.pairing(typing: "(", at: TextCursor(at: 0), pendingClosers: 0, pairsQuotes: true, in: "foo")
                == nil)
        #expect(
            LineEditing.pairing(typing: "'", at: TextCursor(at: 3), pendingClosers: 0, pairsQuotes: true, in: "don")
                == nil)
        #expect(
            LineEditing.pairing(typing: "'", at: TextCursor(at: 0), pendingClosers: 0, pairsQuotes: false, in: "")
                == nil)
    }

    @Test func deletingInsideAFreshPairRemovesBoth() throws {
        let result = try #require(LineEditing.pairDeletion(at: TextCursor(at: 4), pendingClosers: 1, in: "foo()"))
        #expect(apply(result, to: "foo()") == "foo")
        #expect(LineEditing.pairDeletion(at: TextCursor(at: 4), pendingClosers: 0, in: "foo()") == nil)
    }

    @Test func verticalMovesRespectCRLFAndSurrogates() {
        let crlf = "abc\r\nxyz" as NSString
        #expect(MultiCursor.vertical(from: 1, down: true, in: crlf) == 6)
        #expect(MultiCursor.vertical(from: 6, down: false, in: crlf) == 1)
        #expect(MultiCursor.vertical(from: 7, down: false, in: "ab\r\nxyz") == 2)
        let emoji = "abc\n😀😀" as NSString
        #expect(MultiCursor.vertical(from: 1, down: true, in: emoji) == 4)
        #expect(MultiCursor.vertical(from: 3, down: true, in: emoji) == 6)
    }

    @Test func movingTheLastLineDownKeepsTheCursorInsideTheText() throws {
        let text = "a\nb\n" as NSString
        let moved = try #require(LineEditing.moveLines([TextCursor(at: 3)], down: true, in: text))
        #expect(moved.cursors.allSatisfy { $0.head <= text.length && $0.anchor <= text.length })
    }
}
