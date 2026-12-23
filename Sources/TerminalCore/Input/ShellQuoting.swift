import Foundation

public enum ShellQuoting {
    private static let safeScalars = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-./+,:@%=".unicodeScalars)
    private static let doubleQuoteEscapable = Set("\\\"$`".unicodeScalars)
    private static let singleQuote: Unicode.Scalar = "'"
    private static let historyExpansion: Unicode.Scalar = "!"
    private static let backslash: Unicode.Scalar = "\\"

    public static func escape(_ text: String) -> String {
        guard !text.isEmpty else { return "''" }
        if !text.hasPrefix("="), text.unicodeScalars.allSatisfy(safeScalars.contains) { return text }
        return "'" + insideSingleQuotes(text) + "'"
    }

    public static func insideSingleQuotes(_ text: String) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == singleQuote {
                output.append(contentsOf: #"'\''"#.unicodeScalars)
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }

    public static func insideDoubleQuotes(_ text: String) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == historyExpansion {
                output.append(contentsOf: #""'!'""#.unicodeScalars)
                continue
            }
            if doubleQuoteEscapable.contains(scalar) { output.append(backslash) }
            output.append(scalar)
        }
        return String(output)
    }

    public static func insideAnsiCQuotes(_ text: String) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == singleQuote || scalar == backslash { output.append(backslash) }
            output.append(scalar)
        }
        return String(output)
    }

    public static func backslashEscaped(_ text: String, escaping escapable: Set<Unicode.Scalar>) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if escapable.contains(scalar) { output.append(backslash) }
            output.append(scalar)
        }
        return String(output)
    }
}
