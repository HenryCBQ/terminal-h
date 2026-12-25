public struct HexColor: Hashable, Sendable {
    public let hex: UInt32

    public init(_ hex: UInt32) {
        self.hex = hex
    }

    public var red: Double { Double((hex >> 16) & 0xFF) / 255 }
    public var green: Double { Double((hex >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(hex & 0xFF) / 255 }
}

public struct ThemePalette: Hashable, Sendable {
    public let id: String
    public let name: String
    public let isLight: Bool
    public let background: HexColor
    public let foreground: HexColor
    public let cursor: HexColor
    public let selection: HexColor
    public let textSelection: HexColor
    public let chrome: HexColor
    public let divider: HexColor
    public let accent: HexColor
    public let muted: HexColor
    public let danger: HexColor
    public let success: HexColor
    public let warning: HexColor
    public let ansi: [HexColor]

    public static let midnight = ThemePalette(
        id: "medianoche", name: "Medianoche", isLight: false,
        background: HexColor(0x15171C), foreground: HexColor(0xD8DCE4), cursor: HexColor(0x7FB4FF),
        selection: HexColor(0x33405A), textSelection: HexColor(0x2F5C9E), chrome: HexColor(0x1B1E24),
        divider: HexColor(0x2A2E37),
        accent: HexColor(0x7FB4FF), muted: HexColor(0x8A92A3), danger: HexColor(0xF0727B),
        success: HexColor(0x8FD18A), warning: HexColor(0xE8C36A),
        ansi: [
            0x23262E, 0xF0727B, 0x8FD18A, 0xE8C36A, 0x6FA8F5, 0xC59BF0, 0x5FC9D1, 0xC9CED8,
            0x5A6070, 0xFF8A92, 0xA8E6A1, 0xF5D58A, 0x8FBDFF, 0xD7B4FF, 0x7FDDE3, 0xF2F4F8,
        ].map(HexColor.init)
    )

    public static let graphite = ThemePalette(
        id: "grafito", name: "Grafito", isLight: false,
        background: HexColor(0x18181B), foreground: HexColor(0xE4E4E7), cursor: HexColor(0xB197FC),
        selection: HexColor(0x3B3552), textSelection: HexColor(0x6249A8), chrome: HexColor(0x1F1F23),
        divider: HexColor(0x2E2E34),
        accent: HexColor(0xB197FC), muted: HexColor(0x8E8E99), danger: HexColor(0xF47174),
        success: HexColor(0x7DD3A0), warning: HexColor(0xF2C46D),
        ansi: [
            0x27272A, 0xF47174, 0x7DD3A0, 0xF2C46D, 0x7AA7FF, 0xB197FC, 0x67D4D9, 0xD4D4D8,
            0x52525B, 0xFF8F91, 0x9BE5B8, 0xF7D58E, 0x9CBEFF, 0xCBB8FF, 0x8DE3E7, 0xFAFAFA,
        ].map(HexColor.init)
    )

    public static let ocean = ThemePalette(
        id: "oceano", name: "Océano", isLight: false,
        background: HexColor(0x0E1A26), foreground: HexColor(0xCFE2F2), cursor: HexColor(0x4FD1C5),
        selection: HexColor(0x1F3B52), textSelection: HexColor(0x17657A), chrome: HexColor(0x12202E),
        divider: HexColor(0x1F3142),
        accent: HexColor(0x4FD1C5), muted: HexColor(0x7F96AB), danger: HexColor(0xF07B7B),
        success: HexColor(0x7FD8A6), warning: HexColor(0xF3C77A),
        ansi: [
            0x1A2A3A, 0xF07B7B, 0x7FD8A6, 0xF3C77A, 0x5EA8F2, 0xB59CF2, 0x4FD1C5, 0xC3D3E0,
            0x4A6278, 0xFF9696, 0x9DE8BE, 0xF8D899, 0x84C0FA, 0xCDB9FA, 0x7EE3D9, 0xEEF5FB,
        ].map(HexColor.init)
    )

    public static let ember = ThemePalette(
        id: "brasa", name: "Brasa", isLight: false,
        background: HexColor(0x1C1714), foreground: HexColor(0xEDE0D4), cursor: HexColor(0xF4A259),
        selection: HexColor(0x4A3527), textSelection: HexColor(0x8A4F1D), chrome: HexColor(0x231C18),
        divider: HexColor(0x362B24),
        accent: HexColor(0xF4A259), muted: HexColor(0xA6948A), danger: HexColor(0xEF6F5E),
        success: HexColor(0xA9C97E), warning: HexColor(0xF2C66D),
        ansi: [
            0x2B231E, 0xEF6F5E, 0xA9C97E, 0xF2C66D, 0x7FA6D9, 0xD39AC9, 0x79C2B4, 0xDCCFC3,
            0x6B5A4F, 0xFF8A78, 0xC0DB98, 0xF7D68E, 0x9DBDE6, 0xE3B3DA, 0x95D6C9, 0xF8EFE6,
        ].map(HexColor.init)
    )

    public static let paper = ThemePalette(
        id: "papel", name: "Papel", isLight: true,
        background: HexColor(0xFAFAF7), foreground: HexColor(0x2B2D33), cursor: HexColor(0x2F6FEB),
        selection: HexColor(0xCFE0FF), textSelection: HexColor(0x7AABFF), chrome: HexColor(0xF1F1ED),
        divider: HexColor(0xDDDDD6),
        accent: HexColor(0x2F6FEB), muted: HexColor(0x6B7280), danger: HexColor(0xD1343E),
        success: HexColor(0x2E8B57), warning: HexColor(0xB7791F),
        ansi: [
            0x2B2D33, 0xD1343E, 0x2E8B57, 0xB7791F, 0x2F6FEB, 0x8E44AD, 0x13879A, 0x9CA3AF,
            0x6B7280, 0xE5484D, 0x3BA56A, 0xC98A1F, 0x4C84F0, 0xA45CC2, 0x1A9EB3, 0xD1D5DB,
        ].map(HexColor.init)
    )

    public static let all: [ThemePalette] = [.midnight, .graphite, .ocean, .ember, .paper]

    public static func named(_ id: String?) -> ThemePalette {
        let wanted = id?.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return all.first { $0.id == wanted } ?? .midnight
    }
}
