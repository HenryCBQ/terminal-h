import Foundation

public enum CursorStyle: String, Codable, Sendable, CaseIterable {
    case bar
    case block
    case underline
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var fontFamily: String?
    public var fontSize: Double
    public var scrollback: Int
    public var shell: String?
    public var optionAsMeta: Bool
    public var cursorStyle: CursorStyle
    public var cursorBlink: Bool
    public var shellIntegration: Bool
    public var theme: String
    public var inputEditor: Bool
    public var statusBar: Bool

    public static let defaults = AppConfig(
        fontFamily: nil,
        fontSize: 14,
        scrollback: 50_000,
        shell: nil,
        optionAsMeta: false,
        cursorStyle: .bar,
        cursorBlink: true,
        shellIntegration: true,
        theme: ThemePalette.midnight.id,
        inputEditor: true,
        statusBar: true
    )

    public init(
        fontFamily: String?,
        fontSize: Double,
        scrollback: Int,
        shell: String?,
        optionAsMeta: Bool,
        cursorStyle: CursorStyle,
        cursorBlink: Bool,
        shellIntegration: Bool,
        theme: String = ThemePalette.midnight.id,
        inputEditor: Bool = true,
        statusBar: Bool = true
    ) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.scrollback = scrollback
        self.shell = shell
        self.optionAsMeta = optionAsMeta
        self.cursorStyle = cursorStyle
        self.cursorBlink = cursorBlink
        self.shellIntegration = shellIntegration
        self.theme = theme
        self.inputEditor = inputEditor
        self.statusBar = statusBar
    }

    public init(from decoder: Decoder) throws {
        let fallback = AppConfig.defaults
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = try container.decodeIfPresent(String.self, forKey: .fontFamily) ?? fallback.fontFamily
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? fallback.fontSize
        scrollback = try container.decodeIfPresent(Int.self, forKey: .scrollback) ?? fallback.scrollback
        shell = try container.decodeIfPresent(String.self, forKey: .shell) ?? fallback.shell
        optionAsMeta = try container.decodeIfPresent(Bool.self, forKey: .optionAsMeta) ?? fallback.optionAsMeta
        cursorStyle = try container.decodeIfPresent(CursorStyle.self, forKey: .cursorStyle) ?? fallback.cursorStyle
        cursorBlink = try container.decodeIfPresent(Bool.self, forKey: .cursorBlink) ?? fallback.cursorBlink
        shellIntegration =
            try container.decodeIfPresent(Bool.self, forKey: .shellIntegration) ?? fallback.shellIntegration
        theme = try container.decodeIfPresent(String.self, forKey: .theme) ?? fallback.theme
        inputEditor = try container.decodeIfPresent(Bool.self, forKey: .inputEditor) ?? fallback.inputEditor
        statusBar = try container.decodeIfPresent(Bool.self, forKey: .statusBar) ?? fallback.statusBar
    }
}
