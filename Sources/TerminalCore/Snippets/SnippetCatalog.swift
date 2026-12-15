import Foundation

public final class SnippetCatalog {
    private let bundledFile: URL?
    private let userFile: URL
    private let usage: UserDefaults
    private let usageKey = "snippetUsage"

    public private(set) var all: [Snippet] = []
    public private(set) var loadErrors: [String] = []

    public static let userExamples = [
        Snippet(
            category: "personal", title: "Ejemplo: ir a mis proyectos", command: "cd ~/Projects", keywords: "carpeta"),
        Snippet(category: "personal", title: "Ejemplo: saludar", command: "echo \"Hola, {{nombre:mundo}}\""),
    ]

    public init(bundledFile: URL?, userFile: URL, usage: UserDefaults = .standard) {
        self.bundledFile = bundledFile
        self.userFile = userFile
        self.usage = usage
    }

    public func reload() {
        loadErrors = []
        let bundled = bundledFile.map(decode) ?? []
        ensureUserFile()
        let user = decode(userFile)
        let userIDs = Set(user.map(\.id))
        all = user + bundled.filter { !userIDs.contains($0.id) }
    }

    public func ensureUserFile() {
        guard !FileManager.default.fileExists(atPath: userFile.path) else { return }
        try? FileManager.default.createDirectory(
            at: userFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try? encoder.encode(Self.userExamples).write(to: userFile, options: .atomic)
    }

    public func recordUse(_ snippet: Snippet) {
        var table = usageTable
        table[snippet.id] = Date().timeIntervalSince1970
        cachedUsage = table
        usage.set(table, forKey: usageKey)
    }

    public func lastUsed(_ snippet: Snippet) -> TimeInterval {
        usageTable[snippet.id] ?? 0
    }

    private var cachedUsage: [String: TimeInterval]?

    private var usageTable: [String: TimeInterval] {
        if let cachedUsage { return cachedUsage }
        let table = usage.dictionary(forKey: usageKey) as? [String: TimeInterval] ?? [:]
        cachedUsage = table
        return table
    }

    private func decode(_ url: URL) -> [Snippet] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try JSONDecoder().decode([Snippet].self, from: data)
        } catch {
            loadErrors.append("\(url.lastPathComponent): \(error)")
            return []
        }
    }
}
