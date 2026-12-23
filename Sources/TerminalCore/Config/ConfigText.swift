import Foundation

public enum ConfigText {
    public static func setting(_ key: String, to value: String, in text: String) -> String {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let quotedKey = NSRegularExpression.escapedPattern(for: "\"\(key)\"")
        let pattern = quotedKey + #"(\s*:\s*)(?:"(?:[^"\\]|\\.)*"|null|true|false|-?[0-9.eE+-]+)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range, in: text), let separator = Range(match.range(at: 1), in: text)
        {
            return text.replacingCharacters(in: range, with: "\"\(key)\"\(text[separator])\"\(escaped)\"")
        }
        guard let brace = text.firstIndex(of: "{") else { return "{\n  \"\(key)\": \"\(escaped)\"\n}\n" }
        let rest = text[text.index(after: brace)...]
        let isEmpty = rest.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("}")
        let indent =
            rest.split(separator: "\n").dropFirst(0).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { String($0.prefix { $0 == " " || $0 == "\t" }) } ?? "  "
        let entry = "\n\(indent.isEmpty ? "  " : indent)\"\(key)\": \"\(escaped)\"" + (isEmpty ? "\n" : ",")
        var result = text
        result.insert(contentsOf: entry, at: text.index(after: brace))
        return result
    }
}
