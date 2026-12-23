import Foundation

public struct CompletionToken: Equatable, Sendable {
    public let range: Range<Int>
    public let text: String
    public let isCommandPosition: Bool
}

public struct CompletionCandidate: Equatable, Sendable {
    public let insertion: String
    public let display: String
    public let isDirectory: Bool

    public init(insertion: String, display: String, isDirectory: Bool) {
        self.insertion = insertion
        self.display = display
        self.isDirectory = isDirectory
    }
}

public struct CompletionBudget: Equatable, Sendable {
    public let entryLimit: Int
    public let timeLimit: TimeInterval

    public init(entryLimit: Int, timeLimit: TimeInterval) {
        self.entryLimit = entryLimit
        self.timeLimit = timeLimit
    }

    public static let standard = CompletionBudget(entryLimit: 20_000, timeLimit: 0.25)
}

public enum CommandCompletion {
    public typealias HomeLookup = @Sendable (String) -> String?

    public static let homeOfUser: HomeLookup = { user in
        FileManager.default.homeDirectory(forUser: user)?.path
    }

    private static let separators: Set<Character> = ["|", ";", "&", "(", "`", "\n"]
    private static let escapable = Set(" \t\"'\\$`!&;|()<>*?[]{}#".unicodeScalars)
    private static let homeMarker: Unicode.Scalar = "~"
    private static let limit = 300

    private enum Unit {
        static let backslash = UInt16(UInt8(ascii: "\\"))
        static let singleQuote = UInt16(UInt8(ascii: "'"))
        static let doubleQuote = UInt16(UInt8(ascii: "\""))
        static let breaks = Set(" \t\n|;&(".utf16)
    }

    public static func token(in text: String, caret: Int) -> CompletionToken {
        let units = Array(text.utf16)
        let end = min(max(caret, 0), units.count)
        let start = tokenStart(in: units, end: end)
        let word = String(utf16CodeUnits: Array(units[start..<end]), count: end - start)
        let before = String(utf16CodeUnits: Array(units[0..<start]), count: start)
            .trimmingCharacters(in: .whitespaces)
        let isCommand =
            before.isEmpty || before.last.map(separators.contains) == true
            || before.hasSuffix("sudo") && before.split(separator: " ").last == "sudo"
        return CompletionToken(range: start..<end, text: unescaped(word), isCommandPosition: isCommand)
    }

    private static func tokenStart(in units: [UInt16], end: Int) -> Int {
        var start = 0
        var quote: UInt16?
        var index = 0
        while index < end {
            let unit = units[index]
            index += 1
            if unit == Unit.backslash, quote != Unit.singleQuote {
                index += 1
            } else if let open = quote {
                if unit == open { quote = nil }
            } else if unit == Unit.singleQuote || unit == Unit.doubleQuote {
                quote = unit
            } else if Unit.breaks.contains(unit) {
                start = index
            }
        }
        return min(start, end)
    }

    public static func candidates(
        for token: CompletionToken, workingDirectory: String?, commands: [String], home: String = NSHomeDirectory(),
        homeOfUser: HomeLookup = homeOfUser, budget: CompletionBudget = .standard,
        fileManager: FileManager = .default
    ) -> [CompletionCandidate] {
        if token.isCommandPosition, !token.text.contains("/") {
            var seen = Set<String>()
            let names = commands.filter { $0.hasPrefix(token.text) && seen.insert($0).inserted }.sorted()
            return names.prefix(limit).map { CompletionCandidate(insertion: $0 + " ", display: $0, isDirectory: false) }
        }
        return files(
            matching: token.text, workingDirectory: workingDirectory, home: home, homeOfUser: homeOfUser,
            budget: budget, fileManager: fileManager)
    }

    public static func expandingTilde(_ directory: String, home: String, homeOfUser: HomeLookup) -> String? {
        guard directory.hasPrefix("~") else { return directory }
        let afterTilde = directory.dropFirst()
        let user = afterTilde.prefix { $0 != "/" }
        let rest = afterTilde.dropFirst(user.count)
        if user.isEmpty { return home + rest }
        guard let userHome = homeOfUser(String(user)) else { return nil }
        return userHome + rest
    }

    public static func commonPrefix(_ values: [String]) -> String {
        guard var prefix = values.first else { return "" }
        for value in values.dropFirst() {
            while !value.hasPrefix(prefix) { prefix.removeLast() }
            if prefix.isEmpty { break }
        }
        return prefix
    }

    public static func escaped(_ path: String) -> String {
        if path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
            return ShellQuoting.escape(path)
        }
        guard let first = path.unicodeScalars.first else { return "" }
        let rest = String(String.UnicodeScalarView(path.unicodeScalars.dropFirst()))
        let escapableAfterStart = escapable.union([homeMarker])
        let head = ShellQuoting.backslashEscaped(String(first), escaping: escapable)
        return head + ShellQuoting.backslashEscaped(rest, escaping: escapableAfterStart)
    }

    public static func executables(searchPath: String, fileManager: FileManager = .default) -> [String] {
        var names = Set<String>()
        for directory in searchPath.split(separator: ":").map(String.init) where !directory.isEmpty {
            guard let entries = try? fileManager.contentsOfDirectory(atPath: directory) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                if fileManager.isExecutableFile(atPath: directory + "/" + entry) { names.insert(entry) }
            }
        }
        return names.sorted()
    }

    public static func matchingNames(
        in directory: String, prefix: String, budget: CompletionBudget = .standard, fileManager: FileManager = .default
    ) -> [String] {
        let keys: [URLResourceKey] = [.nameKey]
        guard
            let enumerator = fileManager.enumerator(
                at: URL(fileURLWithPath: directory, isDirectory: true), includingPropertiesForKeys: keys,
                options: [.skipsSubdirectoryDescendants, .skipsPackageDescendants], errorHandler: { _, _ in true })
        else { return [] }
        let deadline = Date().addingTimeInterval(budget.timeLimit)
        let showHidden = prefix.hasPrefix(".")
        var names: [String] = []
        var seen = 0
        for case let url as URL in enumerator {
            seen += 1
            if seen > budget.entryLimit || (seen % 256 == 0 && Date() > deadline) { break }
            let name = url.lastPathComponent
            if name.hasPrefix(prefix), showHidden || !name.hasPrefix(".") { names.append(name) }
        }
        return names
    }

    private static func files(
        matching typed: String, workingDirectory: String?, home: String, homeOfUser: HomeLookup,
        budget: CompletionBudget, fileManager: FileManager
    ) -> [CompletionCandidate] {
        let slash = typed.lastIndex(of: "/")
        let directoryPart = slash.map { String(typed[...$0]) } ?? ""
        let namePart = slash.map { String(typed[typed.index(after: $0)...]) } ?? typed
        guard var base = expandingTilde(directoryPart, home: home, homeOfUser: homeOfUser) else { return [] }
        if !base.hasPrefix("/") {
            guard let workingDirectory else { return [] }
            base = (workingDirectory as NSString).appendingPathComponent(base)
        }
        let entries = matchingNames(
            in: base.isEmpty ? "/" : base, prefix: namePart, budget: budget, fileManager: fileManager)
        let matches = entries.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return matches.prefix(limit).map { name in
            var isDirectory: ObjCBool = false
            fileManager.fileExists(atPath: (base as NSString).appendingPathComponent(name), isDirectory: &isDirectory)
            let full = directoryPart + name
            return CompletionCandidate(
                insertion: escaped(full) + (isDirectory.boolValue ? "/" : " "),
                display: name + (isDirectory.boolValue ? "/" : ""), isDirectory: isDirectory.boolValue)
        }
    }

    private static func unescaped(_ word: String) -> String {
        var result = ""
        var escaping = false
        var quote: Character?
        for character in word {
            if escaping {
                escaping = false
            } else if character == "\\", quote != "'" {
                escaping = true
                continue
            } else if character == quote {
                quote = nil
                continue
            } else if quote == nil, character == "'" || character == "\"" {
                quote = character
                continue
            }
            result.append(character)
        }
        return result
    }
}
