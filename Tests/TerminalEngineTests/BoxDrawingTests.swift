import Testing
@testable import TerminalEngine

struct BoxDrawingTests {
    @Test func linesCornersAndBlocksAreRecognised() {
        #expect(VTBoxDrawing.glyph(for: "─") == .lines(VTBoxLines(right: .light, left: .light)))
        #expect(VTBoxDrawing.glyph(for: "┏") == .lines(VTBoxLines(right: .heavy, down: .heavy)))
        #expect(
            VTBoxDrawing.glyph(for: "╬")
                == .lines(VTBoxLines(up: .double, right: .double, down: .double, left: .double)))
        #expect(VTBoxDrawing.glyph(for: "╭") == .arc(corner: .downRight))
        #expect(VTBoxDrawing.glyph(for: "█") == .block(x: 0...1, y: 0...1))
        #expect(VTBoxDrawing.glyph(for: "▄") == .block(x: 0...1, y: 0.5...1))
        #expect(VTBoxDrawing.glyph(for: "▌") == .block(x: 0...0.5, y: 0...1))
        #expect(VTBoxDrawing.glyph(for: "▒") == .shade(alpha: 0.5))
    }

    @Test func ordinaryTextIsLeftToTheFont() {
        #expect(VTBoxDrawing.glyph(for: "a") == nil)
        #expect(VTBoxDrawing.glyph(for: "→") == nil)
        #expect(VTBoxDrawing.glyph(for: "─\u{301}") == nil)
    }
}
