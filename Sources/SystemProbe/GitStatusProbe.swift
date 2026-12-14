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
    static let killGrace: TimeInterval = 0.5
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

    public static func status(of directory: String) -> GitStatusSnapshot? {
        guard let repository = repository(containing: directory), let git = executable(),
            let output = run(git, arguments: arguments(directory: directory))
        else { return nil }
        return GitStatusSnapshot(repository: repository, changes: parse(output))
    }

    static func arguments(directory: String) -> [String] {
        [
            "-c", "core.fsmonitor=false", "-c", "core.quotepath=off", "-C", directory, "status", "--porcelain=v1",
            "-z", "--untracked-files=normal", "--ignore-submodules=dirty", "--", ".",
        ]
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
        guard let contents = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let line = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("gitdir: ") else { return nil }
        let path = String(line.dropFirst("gitdir: ".count))
        return path.hasPrefix("/") ? path : base.appendingPathComponent(path).standardizedFileURL.path
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func set(_ value: Data) {
            lock.lock()
            data = value
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private static func run(_ executable: String, arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ["GIT_OPTIONAL_LOCKS": "0", "LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        environment["HOME"] = NSHomeDirectory()
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let handle = output.fileHandleForReading
        let box = OutputBox()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            box.set(handle.readDataToEndOfFile())
            reading.leave()
        }
        guard reading.wait(timeout: .now() + timeout) == .success else {
            kill(process.processIdentifier, SIGKILL)
            _ = reading.wait(timeout: .now() + killGrace)
            return nil
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return box.get()
    }
}
