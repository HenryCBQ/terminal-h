import Foundation

public enum ShellQuoting {
    private static let safeCharacters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-./+,:@%=")

    public static func escape(_ text: String) -> String {
        guard !text.isEmpty else { return "''" }
        if text.allSatisfy(safeCharacters.contains) { return text }
        return "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
