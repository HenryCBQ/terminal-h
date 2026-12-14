import Foundation
import CoreText

final class VTGlyphCache {
    static let limit = 4_096
    static let boxRange: ClosedRange<UInt32> = 0x2500...0x259F

    private struct LineKey: Hashable {
        let text: String
        let font: ObjectIdentifier
    }

    private struct GlyphKey: Hashable {
        let character: UniChar
        let font: ObjectIdentifier
    }

    private var lines: [LineKey: CTLine] = [:]
    private var glyphs: [GlyphKey: CGGlyph] = [:]
    private var boxes: [UInt32: VTBoxGlyph] = [:]
    private var plainScalars: Set<UInt32> = []

    var lineCount: Int { lines.count }

    func removeAll() {
        lines.removeAll()
        glyphs.removeAll()
    }

    func glyph(for text: String, in font: CTFont) -> CGGlyph? {
        let units = text.utf16
        guard units.count == 1, let character = units.first else { return nil }
        let key = GlyphKey(character: character, font: ObjectIdentifier(font))
        if let cached = glyphs[key] { return cached == 0 ? nil : cached }
        if glyphs.count >= Self.limit { glyphs.removeAll(keepingCapacity: true) }
        var input = character
        var glyph: CGGlyph = 0
        if !CTFontGetGlyphsForCharacters(font, &input, &glyph, 1) { glyph = 0 }
        glyphs[key] = glyph
        return glyph == 0 ? nil : glyph
    }

    func line(for text: String, in font: CTFont) -> CTLine {
        let key = LineKey(text: text, font: ObjectIdentifier(font))
        if let cached = lines[key] { return cached }
        if lines.count >= Self.limit { lines.removeAll(keepingCapacity: true) }
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ])
        let line = CTLineCreateWithAttributedString(attributed)
        lines[key] = line
        return line
    }

    func box(for text: String) -> VTBoxGlyph? {
        let scalars = text.unicodeScalars
        guard scalars.count == 1, let value = scalars.first?.value, Self.boxRange.contains(value),
            !plainScalars.contains(value)
        else { return nil }
        if let cached = boxes[value] { return cached }
        guard let glyph = VTBoxDrawing.glyph(for: text) else {
            plainScalars.insert(value)
            return nil
        }
        boxes[value] = glyph
        return glyph
    }
}
