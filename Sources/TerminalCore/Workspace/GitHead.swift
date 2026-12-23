import Foundation

public enum GitHead {
    public static func branch(at directory: String, fileManager: FileManager = .default) -> String? {
        gitDirectory(at: directory, fileManager: fileManager).flatMap(branch(inGitDirectory:))
    }

    public static func branch(inGitDirectory directory: URL) -> String? {
        read(head: directory.appendingPathComponent("HEAD"))
    }

    public static func gitDirectory(at directory: String, fileManager: FileManager = .default) -> URL? {
        var current = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        while true {
            let dotGit = current.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                return isDirectory.boolValue ? dotGit : linkedDirectory(from: dotGit, base: current)
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }

    static func parse(head contents: String) -> String? {
        let line = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "ref: refs/heads/"
        if line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)) }
        if line.hasPrefix("ref: ") { return String(line.dropFirst(5)) }
        guard line.count >= 7, line.allSatisfy(\.isHexDigit) else { return nil }
        return String(line.prefix(7))
    }

    private static let maximumFileSize = 4096

    private static func read(head: URL) -> String? {
        guard let contents = smallTextFile(head) else { return nil }
        return parse(head: contents)
    }

    static func smallTextFile(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, (values.fileSize ?? .max) <= maximumFileSize
        else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private static func linkedDirectory(from file: URL, base: URL) -> URL? {
        guard let contents = smallTextFile(file) else { return nil }
        let line = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("gitdir: ") else { return nil }
        let path = String(line.dropFirst("gitdir: ".count))
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)
    }
}
