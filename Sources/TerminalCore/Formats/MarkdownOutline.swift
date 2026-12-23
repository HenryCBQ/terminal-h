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
        var fence: (marker: Character, length: Int)?
        var number = 0
        source.enumerateLines { line, _ in
            number += 1
            let trimmed = line.drop { $0 == " " }
            guard line.count - trimmed.count < 4 else { return }
            if let open = fence {
                let length = trimmed.prefix { $0 == open.marker }.count
                let isClosed = length >= open.length && trimmed.dropFirst(length).allSatisfy(\.isWhitespace)
                if isClosed { fence = nil }
                return
            }
            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let length = trimmed.prefix { $0 == marker }.count
                if length >= 3, marker == "~" || !trimmed.dropFirst(length).contains("`") {
                    fence = (marker, length)
                    return
                }
            }
            let hashes = trimmed.prefix { $0 == "#" }.count
            guard hashes > 0, hashes <= maximumLevel else { return }
            let rest = trimmed.dropFirst(hashes)
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return }
            var title = rest.trimmingCharacters(in: .whitespaces)
            let withoutHashes = title.reversed().drop { $0 == "#" }
            if withoutHashes.first?.isWhitespace == true {
                title = String(withoutHashes.drop { $0.isWhitespace }.reversed())
            }
            if title.allSatisfy({ $0 == "#" }) { title = "" }
            guard !title.isEmpty else { return }
            headings.append(MarkdownHeading(level: hashes, title: title, line: number))
        }
        return headings
    }
}
