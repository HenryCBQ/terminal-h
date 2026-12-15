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
        public let isRaw: Bool

        public init(name: String, defaultValue: String?, isRaw: Bool = false) {
            self.name = name
            self.defaultValue = defaultValue
            self.isRaw = isRaw
        }
    }

    private static let rawMarker = "*"

    private static let placeholderPattern = try! NSRegularExpression(
        pattern: #"\{\{\s*([\p{L}\p{N}_][\p{L}\p{N}_ \-]*?\*?)\s*(?::([^}]*))?\}\}"#
    )

    private var placeholderMatches: [NSTextCheckingResult] {
        let range = NSRange(command.startIndex..., in: command)
        return Self.placeholderPattern.matches(in: command, range: range)
    }

    private static func parseName(_ raw: String) -> (name: String, isRaw: Bool) {
        guard raw.hasSuffix(rawMarker) else { return (raw, false) }
        let name = String(raw.dropLast(rawMarker.count)).trimmingCharacters(in: .whitespaces)
        return (name, true)
    }

    public var placeholders: [Placeholder] {
        let text = command as NSString
        var seen = Set<String>()
        var result: [Placeholder] = []
        for match in placeholderMatches {
            let parsed = Self.parseName(text.substring(with: match.range(at: 1)))
            guard seen.insert(parsed.name).inserted else { continue }
            let defaultRange = match.range(at: 2)
            let defaultValue = defaultRange.location == NSNotFound ? nil : text.substring(with: defaultRange)
            result.append(Placeholder(name: parsed.name, defaultValue: defaultValue, isRaw: parsed.isRaw))
        }
        return result
    }

    public func resolvedValues(_ values: [String: String]) -> [String: String] {
        var resolved: [String: String] = [:]
        for placeholder in placeholders {
            let typed = values[placeholder.name] ?? ""
            if !typed.isEmpty {
                resolved[placeholder.name] = typed
            } else if let defaultValue = placeholder.defaultValue, !defaultValue.isEmpty {
                resolved[placeholder.name] = defaultValue
            }
        }
        return resolved
    }

    public func firstMissingPlaceholder(_ values: [String: String]) -> Int? {
        let resolved = resolvedValues(values)
        return placeholders.firstIndex { resolved[$0.name] == nil }
    }

    public func render(_ values: [String: String]) -> String {
        let text = command as NSString
        var output = ""
        var cursor = 0
        var quoting = ShellQuoteTracker()
        for match in placeholderMatches {
            let literal = text.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            output += literal
            quoting.advance(over: literal)
            let parsed = Self.parseName(text.substring(with: match.range(at: 1)))
            if let value = values[parsed.name] {
                output += parsed.isRaw ? value : Self.quote(value, in: quoting.context)
            } else {
                output += text.substring(with: match.range)
            }
            cursor = match.range.location + match.range.length
        }
        return output + text.substring(from: cursor)
    }

    private static func quote(_ value: String, in context: ShellQuoteTracker.Context) -> String {
        switch context {
        case .single:
            return ShellQuoting.insideSingleQuotes(value)
        case .double:
            return ShellQuoting.insideDoubleQuotes(value)
        case .ansiC:
            return ShellQuoting.insideAnsiCQuotes(value)
        case .none:
            if value == "~" { return value }
            if value.hasPrefix("~/") { return "~/" + ShellQuoting.escape(String(value.dropFirst(2))) }
            return ShellQuoting.escape(value)
        }
    }
}
