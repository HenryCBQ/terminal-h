import AppKit
import CoreText

final class VTFont {
    static let minimumSize: CGFloat = 6
    static let maximumSize: CGFloat = 72
    static let lineSpacing: CGFloat = 1.12

    let size: CGFloat
    let family: String?
    let scale: CGFloat
    let regular: CTFont
    let bold: CTFont
    let italic: CTFont
    let boldItalic: CTFont
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let baseline: CGFloat
    let underlineOffset: CGFloat
    let strokeWidth: CGFloat

    init(family: String?, size: CGFloat, scale: CGFloat) {
        self.size = size
        self.family = family
        self.scale = scale
        let base: NSFont =
            family.flatMap { $0.isEmpty ? nil : NSFont(name: $0, size: size) }
            ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        regular = base as CTFont
        bold = Self.variant(of: regular, traits: .traitBold)
        italic = Self.variant(of: regular, traits: .traitItalic)
        boldItalic = Self.variant(of: regular, traits: [.traitBold, .traitItalic])

        var character: UniChar = 0x4D
        var glyph: CGGlyph = 0
        var advance = CGSize.zero
        CTFontGetGlyphsForCharacters(regular, &character, &glyph, 1)
        CTFontGetAdvancesForGlyphs(regular, .horizontal, &glyph, &advance, 1)

        let ascent = CTFontGetAscent(regular)
        let descent = CTFontGetDescent(regular)
        let leading = CTFontGetLeading(regular)
        let pixel = max(scale, 1)
        cellWidth = max((advance.width * pixel).rounded() / pixel, 1)
        cellHeight = max(((ascent + descent + leading) * Self.lineSpacing * pixel).rounded(.up) / pixel, 1)
        baseline = ((ascent + (cellHeight - ascent - descent) / 2) * pixel).rounded() / pixel
        underlineOffset = max(-CTFontGetUnderlinePosition(regular), 1)
        strokeWidth = max(CTFontGetUnderlineThickness(regular), 1 / pixel)
    }

    func font(for attributes: VTCellAttributes) -> CTFont {
        switch (attributes.contains(.bold), attributes.contains(.italic)) {
        case (true, true): return boldItalic
        case (true, false): return bold
        case (false, true): return italic
        case (false, false): return regular
        }
    }

    func columns(for text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): regular])
        )
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        return max(Int((width / cellWidth - 0.05).rounded(.up)), 1)
    }

    private static func variant(of font: CTFont, traits: CTFontSymbolicTraits) -> CTFont {
        CTFontCreateCopyWithSymbolicTraits(font, 0, nil, traits, traits) ?? font
    }
}
