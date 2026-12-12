extension ThemePalette {
    public func color(for kind: TokenKind) -> HexColor {
        switch kind {
        case .keyword: return ansi[5]
        case .type: return ansi[6]
        case .string: return ansi[2]
        case .number, .constant: return ansi[3]
        case .comment, .punctuation: return muted
        case .function, .link: return ansi[4]
        case .property, .key: return isLight ? ansi[4] : ansi[12]
        case .variable, .tag: return ansi[1]
        case .operator: return isLight ? ansi[8] : ansi[14]
        case .attribute: return ansi[3]
        case .heading: return accent
        case .emphasis: return ansi[13]
        }
    }
}
