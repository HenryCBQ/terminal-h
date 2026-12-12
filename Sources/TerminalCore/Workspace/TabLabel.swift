import Foundation

public struct TabLabel: Equatable, Sendable {
    public let title: String
    public let symbol: String
    public let detail: String

    public init(title: String, symbol: String, detail: String) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    private static let symbols: [String: String] = [
        "claude": "sparkles", "codex": "sparkles", "opencode": "sparkles", "gemini": "sparkles",
        "antigravity": "sparkles", "aider": "sparkles",
        "vim": "pencil.line", "nvim": "pencil.line", "vi": "pencil.line", "nano": "pencil.line",
        "emacs": "pencil.line", "hx": "pencil.line", "micro": "pencil.line",
        "node": "shippingbox", "npm": "shippingbox", "npx": "shippingbox", "pnpm": "shippingbox",
        "yarn": "shippingbox", "bun": "shippingbox", "deno": "shippingbox",
        "python": "chevron.left.forwardslash.chevron.right", "python3": "chevron.left.forwardslash.chevron.right",
        "ipython": "chevron.left.forwardslash.chevron.right", "ruby": "chevron.left.forwardslash.chevron.right",
        "irb": "chevron.left.forwardslash.chevron.right",
        "ssh": "network", "mosh": "network", "telnet": "network",
        "git": "arrow.triangle.branch", "lazygit": "arrow.triangle.branch", "gh": "arrow.triangle.branch",
        "docker": "cube", "kubectl": "cube", "k9s": "cube", "podman": "cube",
        "top": "gauge.with.dots.needle.33percent", "htop": "gauge.with.dots.needle.33percent",
        "btop": "gauge.with.dots.needle.33percent",
        "less": "doc.text", "more": "doc.text", "man": "doc.text", "bat": "doc.text", "tail": "doc.text",
        "make": "hammer", "swift": "hammer", "cargo": "hammer", "go": "hammer", "xcodebuild": "hammer",
        "gradle": "hammer", "mvn": "hammer", "cmake": "hammer", "zig": "hammer",
        "psql": "cylinder", "mysql": "cylinder", "sqlite3": "cylinder", "redis-cli": "cylinder",
        "mongosh": "cylinder",
    ]

    private static let wrappers: Set<String> = ["sudo", "env", "time", "nohup", "exec", "command", "caffeinate"]

    public static func make(workingDirectory: String?, runningCommand: String?, processName: String?, home: String)
        -> TabLabel
    {
        let folder = folderName(workingDirectory, home: home)
        let program = processName.flatMap(normalized) ?? runningCommand.flatMap(program(in:))
        let detail = abbreviated(workingDirectory, home: home) ?? ""
        guard let program else { return TabLabel(title: folder, symbol: "terminal", detail: detail) }
        return TabLabel(title: program, symbol: symbol(for: program), detail: detail)
    }

    public static func symbol(for program: String) -> String {
        if let known = symbols[program] { return known }
        if program.hasPrefix("python") { return "chevron.left.forwardslash.chevron.right" }
        return "play"
    }

    public static func program(in command: String) -> String? {
        for word in command.split(whereSeparator: \.isWhitespace).map(String.init) {
            if word.contains("=") && !word.hasPrefix("=") { continue }
            if wrappers.contains(word) || word.hasPrefix("-") { continue }
            return normalized(word)
        }
        return nil
    }

    public static func folderName(_ path: String?, home: String) -> String {
        guard let path, !path.isEmpty else { return "terminal-h" }
        if path == home { return "~" }
        if path == "/" { return "/" }
        return (path as NSString).lastPathComponent
    }

    public static func abbreviated(_ path: String?, home: String) -> String? {
        guard let path, !path.isEmpty else { return nil }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    private static func normalized(_ word: String) -> String? {
        let name = (word as NSString).lastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: "\"'()"))
        guard !name.isEmpty else { return nil }
        return name.hasPrefix("-") ? String(name.dropFirst()) : name
    }
}
