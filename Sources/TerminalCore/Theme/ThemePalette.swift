public struct HexColor: Hashable, Sendable {
    public let hex: UInt32

    public init(_ hex: UInt32) {
        self.hex = hex
    }

    public var red: Double { Double((hex >> 16) & 0xFF) / 255 }
    public var green: Double { Double((hex >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(hex & 0xFF) / 255 }

    public var cssHex: String {
        let digits = String(hex, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }
}

public struct ThemePalette: Sendable {
    public let background: HexColor
    public let foreground: HexColor
    public let cursor: HexColor
    public let selection: HexColor
    public let chrome: HexColor
    public let divider: HexColor
    public let accent: HexColor
    public let muted: HexColor
    public let danger: HexColor
    public let ansi: [HexColor]

    public static let midnight = ThemePalette(
        background: HexColor(0x15171C),
        foreground: HexColor(0xD8DCE4),
        cursor: HexColor(0x7FB4FF),
        selection: HexColor(0x33405A),
        chrome: HexColor(0x1B1E24),
        divider: HexColor(0x2A2E37),
        accent: HexColor(0x7FB4FF),
        muted: HexColor(0x8A92A3),
        danger: HexColor(0xF0727B),
        ansi: [
            0x23262E, 0xF0727B, 0x8FD18A, 0xE8C36A, 0x6FA8F5, 0xC59BF0, 0x5FC9D1, 0xC9CED8,
            0x5A6070, 0xFF8A92, 0xA8E6A1, 0xF5D58A, 0x8FBDFF, 0xD7B4FF, 0x7FDDE3, 0xF2F4F8,
        ].map(HexColor.init)
    )
}
