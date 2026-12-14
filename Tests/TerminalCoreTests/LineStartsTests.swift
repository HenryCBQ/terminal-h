import Foundation
import Testing

@testable import TerminalCore

struct LineStartsTests {
    @Test func indexesEveryLine() {
        let starts = LineStarts("uno\ndos\n\ntres" as NSString)
        #expect(starts.starts == [0, 4, 8, 9])
        #expect(starts.displayLineCount == 4)
        #expect(starts.line(containing: 0) == 0)
        #expect(starts.line(containing: 3) == 0)
        #expect(starts.line(containing: 4) == 1)
        #expect(starts.line(containing: 8) == 2)
        #expect(starts.line(containing: 13) == 3)
        #expect(starts.range(ofLine: 1) == NSRange(location: 4, length: 3))
        #expect(starts.range(ofLine: 3) == NSRange(location: 9, length: 4))
        #expect(starts.range(ofLine: 4) == nil)
    }

    @Test func trailingNewlineIsNotCountedAsALine() {
        #expect(LineStarts("a\nb\n" as NSString).displayLineCount == 2)
        #expect(LineStarts("" as NSString).displayLineCount == 0)
        #expect(LineStarts("a" as NSString).displayLineCount == 1)
    }

    @Test func incrementalUpdatesMatchAFullRebuild() {
        var generator = SystemRandomNumberGenerator()
        let text = NSMutableString(string: "alfa\nbeta\ngamma\n\ndelta\népsilon\n")
        var starts = LineStarts(text)
        let insertions = ["", "x", "\n", "a\nb", "\n\n", "línea\n"]
        for _ in 0..<500 {
            let location = Int.random(in: 0...text.length, using: &generator)
            let length = Int.random(in: 0...min(6, text.length - location), using: &generator)
            let replacement = insertions.randomElement(using: &generator) ?? ""
            text.replaceCharacters(in: NSRange(location: location, length: length), with: replacement)
            let edited = NSRange(location: location, length: (replacement as NSString).length)
            starts.update(editedRange: edited, changeInLength: edited.length - length, in: text)
            #expect(starts == LineStarts(text))
        }
    }

    @Test func deletionsAcrossLinesShiftTheRest() {
        let text = NSMutableString(string: "uno\ndos\ntres\ncuatro\n")
        var starts = LineStarts(text)
        text.replaceCharacters(in: NSRange(location: 2, length: 7), with: "")
        starts.update(editedRange: NSRange(location: 2, length: 0), changeInLength: -7, in: text)
        #expect(starts == LineStarts(text))
        #expect(starts.starts == [0, 6, 13])
    }
}
