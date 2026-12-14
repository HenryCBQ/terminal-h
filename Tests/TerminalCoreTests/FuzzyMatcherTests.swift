import Foundation
import Testing
@testable import TerminalCore

struct FuzzyMatcherTests {
    @Test func emptyQueryMatchesEverything() {
        #expect(FuzzyMatcher.score(query: "", fields: ["git status"]) == 0)
    }

    @Test func missingCharactersDoNotMatch() {
        #expect(FuzzyMatcher.score(query: "xyz", fields: ["git status"]) == nil)
    }

    @Test func ignoresCaseAndDiacritics() {
        #expect(FuzzyMatcher.score(query: "PESTANA", fields: ["Nueva pestaña"]) != nil)
    }

    @Test func wordStartsBeatScatteredMatches() throws {
        let wordStart = try #require(FuzzyMatcher.score(query: "gs", fields: ["git status"]))
        let scattered = try #require(FuzzyMatcher.score(query: "gs", fields: ["logs"]))
        #expect(wordStart > scattered)
    }

    @Test func everyWordMustMatchSomeField() {
        #expect(FuzzyMatcher.score(query: "git push", fields: ["Subir cambios", "git push"]) != nil)
        #expect(FuzzyMatcher.score(query: "git docker", fields: ["git push"]) == nil)
    }

    @Test func prefersTheWordStartOverTheFirstOccurrence() throws {
        let score = try #require(FuzzyMatcher.score(query: "com", fields: ["docker compose"]))
        #expect(score == 9 + 14 + 14)
        let scattered = try #require(FuzzyMatcher.score(query: "com", fields: ["docker-cxoxm"]))
        #expect(score > scattered)
    }

    @Test func prefersAConsecutiveRunLaterInTheText() throws {
        let run = try #require(FuzzyMatcher.score(query: "ab", fields: ["axb ab"]))
        #expect(run == 9 + 14)
    }

    @Test func aRunFromAWordStartBeatsJumpingToAnotherWord() throws {
        let contiguous = try #require(FuzzyMatcher.score(query: "pesta", fields: ["Pestaña siguiente"]))
        let jumping = try #require(FuzzyMatcher.score(query: "pesta", fields: ["Pest anterior"]))
        #expect(contiguous > jumping)
    }

    @Test func foldedTextMarksWordStarts() {
        let text = FuzzyText("Ñandú-git")
        #expect(String(String.UnicodeScalarView(text.scalars)) == "nandu-git")
        #expect(FuzzyMatcher.score(query: FuzzyText("g"), in: text) == 9)
    }

    @Test func scoresTwentyThousandCommandsQuickly() {
        let texts = (0..<20_000).map { FuzzyText("docker compose --file service-\($0).yml up --detach") }
        let words = FuzzyMatcher.words(of: "dcup")
        let start = Date()
        let matched = texts.filter { FuzzyMatcher.score(words: words, in: $0) != nil }.count
        #expect(matched == texts.count)
        #expect(Date().timeIntervalSince(start) < 2)
    }
}
