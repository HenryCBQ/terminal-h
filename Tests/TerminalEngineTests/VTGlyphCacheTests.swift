import CoreText
import Testing
@testable import TerminalEngine

struct VTGlyphCacheTests {
    private let font = VTFont(family: "Menlo", size: 13, scale: 2)

    @Test func complexTextReusesItsLine() {
        let cache = VTGlyphCache()
        let first = cache.line(for: "👍🏽", in: font.regular)
        let second = cache.line(for: "👍🏽", in: font.regular)
        #expect(first === second)
        _ = cache.line(for: "👍🏽", in: font.bold)
        #expect(cache.lineCount == 2)
        cache.removeAll()
        #expect(cache.lineCount == 0)
    }

    @Test func lineCacheIsBounded() {
        let cache = VTGlyphCache()
        for index in 0...(VTGlyphCache.limit + 10) { _ = cache.line(for: "\(index)", in: font.regular) }
        #expect(cache.lineCount <= VTGlyphCache.limit)
    }

    @Test func simpleGlyphsComeFromThePrimaryFont() {
        let cache = VTGlyphCache()
        #expect(cache.glyph(for: "a", in: font.regular) != nil)
        #expect(cache.glyph(for: "a", in: font.regular) == cache.glyph(for: "a", in: font.regular))
        #expect(cache.glyph(for: "ab", in: font.regular) == nil)
        #expect(cache.glyph(for: "👍", in: font.regular) == nil)
    }

    @Test func boxCharactersMatchTheBoxDrawingTable() {
        let cache = VTGlyphCache()
        for text in ["─", "│", "╭", "█", "░", "a", "▔"] {
            #expect(cache.box(for: text) == VTBoxDrawing.glyph(for: text))
            #expect(cache.box(for: text) == VTBoxDrawing.glyph(for: text))
        }
    }

    @Test func preeditWidthCountsWideCharactersAsTwoColumns() {
        #expect(font.columns(for: "ab") == 2)
        #expect(font.columns(for: "日本") == 4)
        #expect(font.columns(for: "") == 0)
    }
}
