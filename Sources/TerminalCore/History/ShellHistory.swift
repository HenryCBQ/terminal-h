import Foundation

public struct HistoryEntry: Equatable, Sendable {
    public let command: String
    public let timestamp: Date?

    public init(command: String, timestamp: Date?) {
        self.command = command
        self.timestamp = timestamp
    }
}

public enum ShellHistory {
    private enum Byte {
        static let newline: UInt8 = 0x0A
        static let carriageReturn: UInt8 = 0x0D
        static let space: UInt8 = 0x20
        static let hash: UInt8 = 0x23
        static let colon: UInt8 = 0x3A
        static let semicolon: UInt8 = 0x3B
        static let backslash: UInt8 = 0x5C
        static let zero: UInt8 = 0x30
        static let nine: UInt8 = 0x39
        static let zshMeta: UInt8 = 0x83
        static let zshMetaMask: UInt8 = 0x20
        static let decimalBase = 10
    }

    private enum Fish {
        static let commandPrefix = "- cmd: "
        static let timestampPrefix = "when: "
        static let relativePath = ".local/share/fish/fish_history"
        static let dataHomeRelativePath = "fish/fish_history"
    }

    private enum Files {
        static let zsh = ".zsh_history"
        static let bash = ".bash_history"
    }

    public static func parseZsh(_ data: Data) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        var pending: [UInt8]?
        var pendingTimestamp: Date?
        for rawLine in lines(of: unmetafied(data)) {
            var line = rawLine
            if pending == nil, let header = extendedHeader(line) {
                pendingTimestamp = header.timestamp
                line = Array(line[header.commandStart...])
            } else if pending == nil {
                pendingTimestamp = nil
            }
            let continues = line.last == Byte.backslash
            if continues { line.removeLast() }
            if pending == nil {
                pending = line
            } else {
                pending?.append(Byte.newline)
                pending?.append(contentsOf: line)
            }
            if !continues, let command = pending {
                append(command, timestamp: pendingTimestamp, to: &entries)
                pending = nil
            }
        }
        if let command = pending { append(command, timestamp: pendingTimestamp, to: &entries) }
        return entries
    }

    public static func parseBash(_ data: Data) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        var timestamp: Date?
        for line in lines(of: [UInt8](data)) {
            if line.first == Byte.hash, line.count > 1, let seconds = decimal(line.dropFirst()) {
                timestamp = Date(timeIntervalSince1970: TimeInterval(seconds))
                continue
            }
            append(line, timestamp: timestamp, to: &entries)
            timestamp = nil
        }
        return entries
    }

    public static func parseFish(_ data: Data) -> [HistoryEntry] {
        var commands: [(command: String, timestamp: Date?)] = []
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix(Fish.commandPrefix) {
                commands.append((unescapeFish(line.dropFirst(Fish.commandPrefix.count)), nil))
                continue
            }
            let trimmed = line.drop(while: { $0 == " " })
            guard trimmed.hasPrefix(Fish.timestampPrefix), let last = commands.last, last.timestamp == nil,
                let seconds = TimeInterval(trimmed.dropFirst(Fish.timestampPrefix.count))
            else { continue }
            commands[commands.count - 1].timestamp = Date(timeIntervalSince1970: seconds)
        }
        return commands.filter { !$0.command.isEmpty }.map {
            HistoryEntry(command: $0.command, timestamp: $0.timestamp)
        }
    }

    public static func load(home: URL, environment: [String: String]) -> [HistoryEntry] {
        var batches: [[HistoryEntry]] = []
        if let histfile = environment["HISTFILE"], !histfile.isEmpty {
            let url = resolve(histfile, home: home)
            if let data = try? Data(contentsOf: url) { batches.append(parseAutodetected(data, url: url)) }
        } else {
            let zshDirectory = environment["ZDOTDIR"].flatMap { $0.isEmpty ? nil : resolve($0, home: home) } ?? home
            if let data = try? Data(contentsOf: zshDirectory.appendingPathComponent(Files.zsh)) {
                batches.append(parseZsh(data))
            }
            if let data = try? Data(contentsOf: home.appendingPathComponent(Files.bash)) {
                batches.append(parseBash(data))
            }
        }
        if let data = try? Data(contentsOf: fishHistory(home: home, environment: environment)) {
            batches.append(parseFish(data))
        }
        return merged(batches)
    }

    public static func deduplicated(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        var seen = Set<String>()
        var kept: [HistoryEntry] = []
        for entry in entries.reversed() where seen.insert(entry.command).inserted {
            kept.append(entry)
        }
        return kept.reversed()
    }

    static func merged(_ batches: [[HistoryEntry]]) -> [HistoryEntry] {
        let all = batches.flatMap { $0 }
        let untimed = all.filter { $0.timestamp == nil }
        let timed = all.enumerated().compactMap { offset, entry in
            entry.timestamp.map { (offset: offset, date: $0, entry: entry) }
        }
        let ordered = timed.sorted { lhs, rhs in
            lhs.date == rhs.date ? lhs.offset < rhs.offset : lhs.date < rhs.date
        }
        return untimed + ordered.map(\.entry)
    }

    private static func parseAutodetected(_ data: Data, url: URL) -> [HistoryEntry] {
        if url.lastPathComponent.contains("fish") { return parseFish(data) }
        let name = url.lastPathComponent
        if name.contains("zsh") { return parseZsh(data) }
        if name.contains("bash") { return parseBash(data) }
        let historyLines = lines(of: [UInt8](data))
        if historyLines.contains(where: { extendedHeader($0) != nil }) { return parseZsh(data) }
        let looksLikeBash = historyLines.contains { line in
            line.first == Byte.hash && line.count > 1 && decimal(line.dropFirst()) != nil
        }
        return looksLikeBash ? parseBash(data) : parseZsh(data)
    }

    private static func fishHistory(home: URL, environment: [String: String]) -> URL {
        if let dataHome = environment["XDG_DATA_HOME"], !dataHome.isEmpty {
            return resolve(dataHome, home: home).appendingPathComponent(Fish.dataHomeRelativePath)
        }
        return home.appendingPathComponent(Fish.relativePath)
    }

    private static func resolve(_ path: String, home: URL) -> URL {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home.appendingPathComponent(String(path.dropFirst(2))) }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return home.appendingPathComponent(path)
    }

    private static func unmetafied(_ data: Data) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(data.count)
        var escapeNext = false
        for byte in data {
            if escapeNext {
                output.append(byte ^ Byte.zshMetaMask)
                escapeNext = false
            } else if byte == Byte.zshMeta {
                escapeNext = true
            } else {
                output.append(byte)
            }
        }
        return output
    }

    private static func lines(of bytes: [UInt8]) -> [[UInt8]] {
        bytes.split(separator: Byte.newline, omittingEmptySubsequences: false).map { line in
            line.last == Byte.carriageReturn ? Array(line.dropLast()) : Array(line)
        }
    }

    private static func extendedHeader(_ line: [UInt8]) -> (timestamp: Date, commandStart: Int)? {
        guard line.count > 2, line[0] == Byte.colon, line[1] == Byte.space else { return nil }
        guard let colon = line[2...].firstIndex(of: Byte.colon), let seconds = decimal(line[2..<colon]) else {
            return nil
        }
        guard let semicolon = line[colon...].firstIndex(of: Byte.semicolon),
            decimal(line[(colon + 1)..<semicolon]) != nil
        else { return nil }
        return (Date(timeIntervalSince1970: TimeInterval(seconds)), semicolon + 1)
    }

    private static func decimal(_ bytes: ArraySlice<UInt8>) -> Int? {
        guard !bytes.isEmpty else { return nil }
        var value = 0
        for byte in bytes {
            guard byte >= Byte.zero && byte <= Byte.nine else { return nil }
            let (product, overflow) = value.multipliedReportingOverflow(by: Byte.decimalBase)
            guard !overflow else { return nil }
            let (sum, sumOverflow) = product.addingReportingOverflow(Int(byte - Byte.zero))
            guard !sumOverflow else { return nil }
            value = sum
        }
        return value
    }

    private static func append(_ bytes: [UInt8], timestamp: Date?, to entries: inout [HistoryEntry]) {
        let command = String(decoding: bytes, as: UTF8.self)
        guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        entries.append(HistoryEntry(command: command, timestamp: timestamp))
    }

    private static func unescapeFish(_ text: Substring) -> String {
        var result = ""
        var escaping = false
        for character in text {
            if escaping {
                switch character {
                case "n": result.append("\n")
                case "\\": result.append("\\")
                default:
                    result.append("\\")
                    result.append(character)
                }
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        if escaping { result.append("\\") }
        return result
    }
}
