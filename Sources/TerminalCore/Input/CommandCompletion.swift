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

public enum CommandCompletion {
    private static let separators: Set<Character> = ["|", ";", "&", "(", "`"]
    private static let escapable = Set(" \t\"'\\$`!&;|()<>*?[]{}#~")
    private static let limit = 300

    public static func token(in text: String, caret: Int) -> CompletionToken {
        let units = Array(text.utf16)
        let end = min(max(caret, 0), units.count)
        var start = end
        while start > 0 {
            let previous = units[start - 1]
            let escaped = start > 1 && units[start - 2] == 0x5C
            if (previous == 0x20 || previous == 0x09 || previous == 0x0A) && !escaped { break }
            if [0x7C, 0x3B, 0x26, 0x28].contains(previous) && !escaped { break }
            start -= 1
        }
        let word = String(utf16CodeUnits: Array(units[start..<end]), count: end - start)
        let before = String(utf16CodeUnits: Array(units[0..<start]), count: start)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isCommand =
            before.isEmpty || before.last.map(separators.contains) == true
            || before.hasSuffix("sudo") && before.split(separator: " ").last == "sudo"
        return CompletionToken(range: start..<end, text: unescaped(word), isCommandPosition: isCommand)
    }

    public static func candidates(
        for token: CompletionToken, workingDirectory: String?, commands: [String], home: String = NSHomeDirectory(),
        fileManager: FileManager = .default
    ) -> [CompletionCandidate] {
        if token.isCommandPosition, !token.text.contains("/") {
            var seen = Set<String>()
            let names = commands.filter { $0.hasPrefix(token.text) && seen.insert($0).inserted }.sorted()
            return names.prefix(limit).map { CompletionCandidate(insertion: $0 + " ", display: $0, isDirectory: false) }
        }
        return files(matching: token.text, workingDirectory: workingDirectory, home: home, fileManager: fileManager)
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
        var result = ""
        for character in path {
            if escapable.contains(character), !(character == "~" && result.isEmpty) { result.append("\\") }
            result.append(character)
        }
        return result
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

    private static func files(
        matching typed: String, workingDirectory: String?, home: String, fileManager: FileManager
    ) -> [CompletionCandidate] {
        let slash = typed.lastIndex(of: "/")
        let directoryPart = slash.map { String(typed[...$0]) } ?? ""
        let namePart = slash.map { String(typed[typed.index(after: $0)...]) } ?? typed
        var base = directoryPart
        if base.hasPrefix("~") { base = home + base.dropFirst() }
        if !base.hasPrefix("/") {
            guard let workingDirectory else { return [] }
            base = (workingDirectory as NSString).appendingPathComponent(base)
        }
        guard let entries = try? fileManager.contentsOfDirectory(atPath: base.isEmpty ? "/" : base) else { return [] }
        let showHidden = namePart.hasPrefix(".")
        let matches =
            entries
            .filter { $0.hasPrefix(namePart) && (showHidden || !$0.hasPrefix(".")) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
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
        for character in word {
            if character == "\\", !escaping {
                escaping = true
                continue
            }
            escaping = false
            result.append(character)
        }
        return result
    }
}
