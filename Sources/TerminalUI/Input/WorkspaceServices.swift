import AppKit
import TerminalCore

public final class WorkspaceServices {
    public var config: AppConfig
    public let history = CommandHistory()

    public init(config: AppConfig) {
        self.config = config
    }

    var editorFont: NSFont {
        let size = CGFloat(config.fontSize) + 1
        if let family = config.fontFamily, !family.isEmpty, let font = NSFont(name: family, size: size) { return font }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

public final class CommandHistory {
    private static let builtins = [
        "alias", "bg", "cd", "echo", "eval", "exec", "exit", "export", "fg", "history", "jobs", "kill", "popd",
        "pushd", "pwd", "read", "set", "source", "type", "unalias", "unset", "which",
    ]
    private static let extraPaths = [
        "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "~/.local/bin", "~/.cargo/bin", "~/go/bin",
        "~/.bun/bin", "~/.deno/bin",
    ]

    private(set) var list = HistoryList()
    private(set) var commandNames: [String] = []
    private var knownCommands: Set<String> = []
    private var outcomes: [String: CommandOutcome] = [:]
    private var loading = false
    private var loaded = false

    public init() {}

    func loadIfNeeded() {
        guard !loaded, !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async {
            let home = NSHomeDirectory()
            let environment = ProcessInfo.processInfo.environment
            let entries = ShellHistory.deduplicated(
                ShellHistory.load(home: URL(fileURLWithPath: home), environment: environment))
            let names = Self.builtins + CommandCompletion.executables(searchPath: Self.searchPath(home: home))
            DispatchQueue.main.async {
                var merged = HistoryList(entries.map(\.command))
                self.list.commands.forEach { merged.append($0) }
                self.list = merged
                self.commandNames = Array(Set(names)).sorted()
                self.knownCommands = Set(names)
                self.loading = false
                self.loaded = true
            }
        }
    }

    func record(_ command: String, outcome: CommandOutcome? = nil) {
        list.append(command)
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if let outcome { outcomes[trimmed] = outcome }
    }

    func outcome(of command: String) -> CommandOutcome? { outcomes[command] }

    func isKnownCommand(_ name: String) -> Bool { knownCommands.contains(name) }

    private static func searchPath(home: String) -> String {
        var directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let system = (try? String(contentsOfFile: "/etc/paths", encoding: .utf8)) ?? ""
        directories += system.split(separator: "\n").map(String.init)
        if let extra = try? FileManager.default.contentsOfDirectory(atPath: "/etc/paths.d") {
            for file in extra {
                let contents = (try? String(contentsOfFile: "/etc/paths.d/" + file, encoding: .utf8)) ?? ""
                directories += contents.split(separator: "\n").map(String.init)
            }
        }
        directories += extraPaths.map { $0.hasPrefix("~") ? home + $0.dropFirst() : $0 }
        var seen = Set<String>()
        return directories.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ":")
    }
}
