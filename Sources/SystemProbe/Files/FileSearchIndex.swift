import Foundation

public struct IndexedFile: Equatable, Sendable {
    public let relativePath: String
    public let isDirectory: Bool

    public init(relativePath: String, isDirectory: Bool) {
        self.relativePath = relativePath
        self.isDirectory = isDirectory
    }

    public var name: String { (relativePath as NSString).lastPathComponent }

    public var folder: String { (relativePath as NSString).deletingLastPathComponent }
}

public struct FileSearchSnapshot: Equatable, Sendable {
    public let files: [IndexedFile]
    public let isComplete: Bool

    public init(files: [IndexedFile], isComplete: Bool) {
        self.files = files
        self.isComplete = isComplete
    }
}

public enum FileSearchIndex {
    public static let defaultLimit = 100_000
    public static let skippedFolders: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", ".build", "DerivedData", "__pycache__", ".venv", ".next", ".cache",
        ".Trash",
    ]

    public static func scan(
        _ root: URL, showsHidden: Bool, limit: Int = defaultLimit, isCancelled: () -> Bool = { false }
    ) -> FileSearchSnapshot {
        let rootPath = root.standardizedFileURL.path
        let prefixLength = (rootPath == "/" ? rootPath : rootPath + "/").utf8.count
        var files: [IndexedFile] = []
        var complete = true
        FileTreeWalk.walk(rootPath, readsSizes: false) { entry in
            if files.count.isMultiple(of: 1024), isCancelled() {
                complete = false
                return .stop
            }
            let hidden =
                entry.name.hasPrefix(".")
                || (entry.level == 1 && entry.kind == .directory && !showsHidden && hasHiddenFlag(entry.path))
            if entry.kind == .directory, skippedFolders.contains(entry.name) || (hidden && !showsHidden) {
                return .skipChildren
            }
            if hidden && !showsHidden { return .proceed }
            guard files.count < limit else {
                complete = false
                return .stop
            }
            let relative = String(decoding: entry.path.utf8.dropFirst(prefixLength), as: UTF8.self)
            files.append(IndexedFile(relativePath: relative, isDirectory: entry.kind == .directory))
            return entry.kind == .directory && entry.name.hasSuffix(".app") ? .skipChildren : .proceed
        }
        return FileSearchSnapshot(files: files, isComplete: complete)
    }

    public static func isSkipped(_ path: String, under root: String) -> Bool {
        let prefix = root == "/" ? root : root + "/"
        guard path.hasPrefix(prefix) else { return false }
        return path.dropFirst(prefix.count).split(separator: "/").contains { skippedFolders.contains(String($0)) }
    }

    private static func hasHiddenFlag(_ path: String) -> Bool {
        var information = stat()
        return lstat(path, &information) == 0 && information.st_flags & UInt32(UF_HIDDEN) != 0
    }
}
