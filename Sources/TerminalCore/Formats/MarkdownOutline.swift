import Foundation

public struct MarkdownHeading: Equatable, Sendable {
    public let level: Int
    public let title: String
    public let line: Int

    public init(level: Int, title: String, line: Int) {
        self.level = level
        self.title = title
        self.line = line
    }
}

public enum MarkdownOutline {
    public static let maximumLevel = 6

    public static func headings(in source: String) -> [MarkdownHeading] {
        var headings: [MarkdownHeading] = []
        var fence: Character?
        var number = 0
        source.enumerateLines { line, _ in
            number += 1
            let trimmed = line.drop { $0 == " " }
            guard line.count - trimmed.count < 4 else { return }
            if let marker = trimmed.first, marker == "`" || marker == "~",
                trimmed.prefix(3).allSatisfy({ $0 == marker }),
                trimmed.count >= 3
            {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                return
            }
            guard fence == nil else { return }
            let hashes = trimmed.prefix { $0 == "#" }.count
            guard hashes > 0, hashes <= maximumLevel else { return }
            let rest = trimmed.dropFirst(hashes)
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return }
            var title = rest.trimmingCharacters(in: .whitespaces)
            if let closing = title.range(of: #"\s+#+$"#, options: .regularExpression) { title.removeSubrange(closing) }
            if title.allSatisfy({ $0 == "#" }) { title = "" }
            guard !title.isEmpty else { return }
            headings.append(MarkdownHeading(level: hashes, title: title, line: number))
        }
        return headings
    }
}
