import Foundation

public struct Snippet: Codable, Hashable, Sendable {
    public var category: String
    public var title: String
    public var command: String
    public var keywords: String?
    public var danger: Bool?

    public init(category: String, title: String, command: String, keywords: String? = nil, danger: Bool? = nil) {
        self.category = category
        self.title = title
        self.command = command
        self.keywords = keywords
        self.danger = danger
    }

    public var isDangerous: Bool { danger ?? false }
    public var id: String { category + "|" + command }

    public struct Placeholder: Hashable, Sendable {
        public let name: String
        public let defaultValue: String?
    }

    private static let placeholderPattern = try! NSRegularExpression(
        pattern: #"\{\{\s*([^}:]+?)\s*(?::([^}]*))?\}\}"#
    )

    private var placeholderMatches: [NSTextCheckingResult] {
        let range = NSRange(command.startIndex..., in: command)
        return Self.placeholderPattern.matches(in: command, range: range)
    }

    public var placeholders: [Placeholder] {
        let text = command as NSString
        var seen = Set<String>()
        var result: [Placeholder] = []
        for match in placeholderMatches {
            let name = text.substring(with: match.range(at: 1))
            guard seen.insert(name).inserted else { continue }
            let defaultRange = match.range(at: 2)
            let defaultValue = defaultRange.location == NSNotFound ? nil : text.substring(with: defaultRange)
            result.append(Placeholder(name: name, defaultValue: defaultValue))
        }
        return result
    }

    public func render(_ values: [String: String]) -> String {
        let text = command as NSString
        var output = ""
        var cursor = 0
        for match in placeholderMatches {
            output += text.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let name = text.substring(with: match.range(at: 1))
            output += values[name] ?? text.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        return output + text.substring(from: cursor)
    }
}
