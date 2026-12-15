import Foundation
import SystemProbe

final class FileNode: NSObject {
    private(set) var entry: FileEntry
    let resolvedPath: String
    var children: [FileNode]?
    var isUnreadable = false
    var isLoading = false
    var searchHint: String?

    init(_ entry: FileEntry, resolvedPath: String) {
        self.entry = entry
        self.resolvedPath = resolvedPath
        super.init()
    }

    convenience init(root entry: FileEntry) {
        self.init(entry, resolvedPath: FileListing.resolvedPath(of: entry.url))
    }

    var url: URL { entry.url }
    var name: String { entry.name }
    var isExpandable: Bool { entry.isExpandable }
    var needsListing: Bool { children == nil && isExpandable && !isLoading }

    func merge(_ entries: [FileEntry]?) {
        isLoading = false
        guard let entries else {
            children = []
            isUnreadable = true
            return
        }
        isUnreadable = false
        let existing = Dictionary((children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        children = entries.map { entry in
            if let node = existing[entry.name], node.entry.describesSameItem(as: entry) {
                node.entry = entry
                return node
            }
            return FileNode(entry, resolvedPath: FileListing.resolvedPath(of: entry, inResolvedParent: resolvedPath))
        }
    }

    func loadedDirectories() -> [FileNode] {
        guard let children else { return [] }
        return [self] + children.filter(\.isExpandable).flatMap { $0.loadedDirectories() }
    }

    func node(atResolvedPath path: String) -> FileNode? {
        if resolvedPath == path { return self }
        guard path.hasPrefix(resolvedPath == "/" ? "/" : resolvedPath + "/") else { return nil }
        for child in children ?? [] where child.isExpandable {
            if let found = child.node(atResolvedPath: path) { return found }
        }
        return nil
    }
}
