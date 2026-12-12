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
}
