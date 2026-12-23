import AppKit

extension NSFont {
    public var bold: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask) }

    public var italic: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask) }

    public var lineHeight: CGFloat { ceil(ascender - descender + leading) }
}
