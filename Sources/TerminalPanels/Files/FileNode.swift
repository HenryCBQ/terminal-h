import Foundation

final class FileNode: NSObject {
    let entry: FileEntry
    var children: [FileNode]?
    var isUnreadable = false

    init(_ entry: FileEntry) {
        self.entry = entry
        super.init()
    }

    var url: URL { entry.url }
    var name: String { entry.name }
    var isExpandable: Bool { entry.isExpandable }

    private(set) lazy var resolvedPath: String = FileNode.resolvedPath(of: entry.url)

    static func resolvedPath(of url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    func merge(_ entries: [FileEntry]?) {
        guard let entries else {
            children = []
            isUnreadable = true
            return
        }
        isUnreadable = false
        let existing = Dictionary((children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        children = entries.map { entry in
            if let node = existing[entry.name], node.entry == entry { return node }
            return FileNode(entry)
        }
    }

    func loadedDirectories() -> [FileNode] {
        guard let children else { return [] }
        return [self] + children.filter(\.isExpandable).flatMap { $0.loadedDirectories() }
    }
}
