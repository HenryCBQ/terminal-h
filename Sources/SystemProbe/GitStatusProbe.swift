import Foundation

public enum GitChange: Int, Comparable, Sendable {
    case untracked
    case added
    case renamed
    case modified
    case deleted
    case conflicted

    public static func < (lhs: GitChange, rhs: GitChange) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct GitRepository: Equatable, Sendable {
    public let topLevel: String
    public let gitDirectory: String
}

public struct GitStatusSnapshot: Equatable, Sendable {
    public let repository: GitRepository
    public let files: [String: GitChange]
    public let folders: [String: GitChange]
    public let untrackedFolders: Set<String>

    public init(repository: GitRepository, changes: [String: GitChange]) {
        self.repository = repository
        var files: [String: GitChange] = [:]
        var folders: [String: GitChange] = [:]
        var untrackedFolders = Set<String>()
        for (relative, change) in changes {
            let isFolder = relative.hasSuffix("/")
            let trimmed = isFolder ? String(relative.dropLast()) : relative
            let absolute = repository.topLevel == "/" ? "/" + trimmed : repository.topLevel + "/" + trimmed
            if isFolder {
                untrackedFolders.insert(absolute)
                folders[absolute] = max(folders[absolute] ?? change, change)
            } else {
                files[absolute] = max(files[absolute] ?? change, change)
            }
            var parent = (absolute as NSString).deletingLastPathComponent
            while parent.count >= repository.topLevel.count, parent != absolute {
                folders[parent] = max(folders[parent] ?? change, change)
                if parent == repository.topLevel || parent == "/" { break }
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        self.files = files
        self.folders = folders
        self.untrackedFolders = untrackedFolders
    }

    public func change(at path: String, isDirectory: Bool) -> GitChange? {
        if isDirectory, let folder = folders[path] { return folder }
        if let file = files[path] { return file }
        var parent = (path as NSString).deletingLastPathComponent
        while parent.count >= repository.topLevel.count {
            if untrackedFolders.contains(parent) { return .untracked }
            if parent == repository.topLevel || parent == "/" { break }
            parent = (parent as NSString).deletingLastPathComponent
        }
        return nil
    }
}

public enum GitStatusProbe {
    static let timeout: TimeInterval = 3
    private static let maximumLinkSize = 64 * 1024
    private static let candidates = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"]
    private static let developerDirectories = ["/Library/Developer/CommandLineTools", "/Applications/Xcode.app"]

    public static func repository(containing directory: String, fileManager: FileManager = .default)
        -> GitRepository?
    {
        var current = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        while true {
            let dotGit = current.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                let gitDirectory = isDirectory.boolValue ? dotGit.path : linkedDirectory(from: dotGit, base: current)
                guard let gitDirectory else { return nil }
                return GitRepository(topLevel: current.path, gitDirectory: gitDirectory)
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }

    public enum Reading: Equatable, Sendable {
        case notARepository
        case unavailable
        case snapshot(GitStatusSnapshot)
    }

    public static func status(of directory: String) -> GitStatusSnapshot? {
        guard case .snapshot(let snapshot) = read(directory) else { return nil }
        return snapshot
    }

    public static func read(_ directory: String) -> Reading {
        guard let repository = repository(containing: directory) else { return .notARepository }
        guard let git = executable(), let overrides = filterOverrides(git, directory: directory),
            case .finished(status: 0, let output) = run(
                git, arguments: overrides + arguments(directory: directory))
        else {
            return .unavailable
        }
        return .snapshot(GitStatusSnapshot(repository: repository, changes: parse(output)))
    }

    static func arguments(directory: String) -> [String] {
        [
            "-c", "core.fsmonitor=false", "-c", "core.quotepath=off", "-C", directory, "status", "--porcelain=v1",
            "-z", "--untracked-files=normal", "--ignore-submodules=dirty", "--", ".",
        ]
    }

    private static func filterOverrides(_ git: String, directory: String) -> [String]? {
        let query = [
            "-C", directory, "config", "--includes", "--show-scope", "--name-only", "-z", "--get-regexp",
            #"^filter\..*\.(clean|smudge|process|required)$"#,
        ]
        switch run(git, arguments: query) {
        case .finished(status: 0, let output): return filterOverrides(listing: output)
        case .finished(status: 1, _): return []
        default: return nil
        }
    }

    static func filterOverrides(listing: Data) -> [String]? {
        let fields = listing.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        var filters = Set<String>()
        for index in stride(from: 0, to: fields.count - 1, by: 2)
        where fields[index] == "local" || fields[index] == "worktree" {
            let key = fields[index + 1]
            guard let dot = key.lastIndex(of: "."), !key.contains("=") else { return nil }
            filters.insert(String(key[..<dot]))
        }
        return filters.sorted().flatMap {
            ["-c", "\($0).clean=", "-c", "\($0).process=", "-c", "\($0).required=false"]
        }
    }

    static func parse(_ data: Data) -> [String: GitChange] {
        var result: [String: GitChange] = [:]
        let fields = data.split(separator: 0, omittingEmptySubsequences: true)
        var index = 0
        while index < fields.count {
            let field = Array(fields[index])
            index += 1
            guard field.count > 3, field[2] == UInt8(ascii: " ") else { continue }
            let x = Character(UnicodeScalar(field[0]))
            let y = Character(UnicodeScalar(field[1]))
            if x == "R" || x == "C" { index += 1 }
            guard let change = change(x: x, y: y) else { continue }
            let path = String(decoding: field[3...], as: UTF8.self)
            result[path] = max(result[path] ?? change, change)
        }
        return result
    }

    static func change(x: Character, y: Character) -> GitChange? {
        switch (x, y) {
        case ("?", "?"): return .untracked
        case ("!", "!"): return nil
        case ("U", _), (_, "U"), ("A", "A"), ("D", "D"): return .conflicted
        case ("D", _), (_, "D"): return .deleted
        case ("R", _), ("C", _): return .renamed
        case ("A", _): return .added
        default: return .modified
        }
    }

    private static func executable(fileManager: FileManager = .default) -> String? {
        candidates.first { path in
            guard fileManager.isExecutableFile(atPath: path) else { return false }
            guard path == "/usr/bin/git" else { return true }
            return developerDirectories.contains { fileManager.fileExists(atPath: $0) }
        }
    }

    private static func linkedDirectory(from file: URL, base: URL) -> String? {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= maximumLinkSize, let contents = try? String(contentsOf: file, encoding: .utf8) else {
            return nil
        }
        let line = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("gitdir: ") else { return nil }
        let path = String(line.dropFirst("gitdir: ".count))
        return path.hasPrefix("/") ? path : base.appendingPathComponent(path).standardizedFileURL.path
    }

    private static func run(_ executable: String, arguments: [String]) -> BoundedCommand.Outcome {
        let environment = [
            "GIT_OPTIONAL_LOCKS": "0", "LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": NSHomeDirectory(),
        ]
        return BoundedCommand.run(
            executable, arguments, environment: environment, until: Date().addingTimeInterval(timeout))
    }
}
