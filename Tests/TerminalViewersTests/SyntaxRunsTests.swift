import Foundation
import TerminalCore
import Testing

@testable import TerminalViewers

struct SyntaxRunsTests {
    private func token(_ kind: TokenKind, _ range: Range<Int>) -> SyntaxToken {
        SyntaxToken(kind: kind, range: range)
    }

    private func kinds(_ runs: SyntaxRuns) -> [TokenKind?] {
        var result: [TokenKind?] = []
        for run in runs.runs {
            result += Array(repeating: run.kind, count: run.end - run.start)
        }
        return result
    }

    @Test func tokensCoverTheWholeDocument() {
        let runs = SyntaxRuns(tokens: [token(.keyword, 0..<3), token(.string, 5..<8)], length: 10)
        #expect(runs.runs.map(\.start) == [0, 3, 5, 8])
        #expect(runs.runs.map(\.end) == [3, 5, 8, 10])
        #expect(runs.runs.map(\.kind) == [.keyword, nil, .string, nil])
    }

    @Test func laterTokensPaintOverEarlierOnes() {
        let runs = SyntaxRuns(tokens: [token(.string, 0..<8), token(.keyword, 2..<4)], length: 8)
        #expect(kinds(runs) == [.string, .string, .keyword, .keyword, .string, .string, .string, .string])
    }

    @Test func onlyChangedStretchesAreReported() {
        let old = SyntaxRuns(tokens: [token(.keyword, 0..<3), token(.string, 5..<8)], length: 10)
        let new = SyntaxRuns(tokens: [token(.keyword, 0..<3), token(.comment, 4..<10)], length: 10)
        let changes = SyntaxRuns.differences(from: old, to: new)
        #expect(changes == [SyntaxRuns.Run(start: 4, end: 10, kind: .comment)])
        #expect(SyntaxRuns.differences(from: new, to: new).isEmpty)
    }

    @Test func differentLengthsRepaintEverything() {
        let old = SyntaxRuns(length: 5)
        let new = SyntaxRuns(tokens: [token(.number, 0..<1)], length: 6)
        #expect(SyntaxRuns.differences(from: old, to: new) == new.runs)
    }

    @Test func splicingMatchesAFreshComputation() {
        var generator = SystemRandomNumberGenerator()
        let palette: [TokenKind?] = [nil, .keyword, .string, .comment]
        var reference: [TokenKind?] = (0..<60).map { _ in palette.randomElement(using: &generator) ?? nil }
        var runs = Self.runs(from: reference)
        for _ in 0..<300 {
            let start = Int.random(in: 0...reference.count, using: &generator)
            let removed = Int.random(in: 0...min(5, reference.count - start), using: &generator)
            let inserted: [TokenKind?] = (0..<Int.random(in: 0...6, using: &generator)).map { _ in
                palette.randomElement(using: &generator) ?? nil
            }
            reference.replaceSubrange(start..<(start + removed), with: inserted)
            runs.splice(replacingOld: start..<(start + removed), with: Self.runs(from: inserted))
            #expect(kinds(runs) == reference)
            #expect(runs.length == reference.count)
            #expect(runs == Self.runs(from: reference))
        }
    }

    private static func runs(from kinds: [TokenKind?]) -> SyntaxRuns {
        var tokens: [SyntaxToken] = []
        for (index, kind) in kinds.enumerated() {
            if let kind { tokens.append(SyntaxToken(kind: kind, range: index..<(index + 1))) }
        }
        return SyntaxRuns(tokens: tokens, length: kinds.count)
    }
}
