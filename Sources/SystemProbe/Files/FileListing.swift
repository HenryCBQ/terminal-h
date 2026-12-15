import Foundation

public struct FileEntry: Equatable, Sendable {
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymbolicLink: Bool
    public let size: Int64?

    public init(
        name: String, url: URL, isDirectory: Bool, isPackage: Bool, isSymbolicLink: Bool = false, size: Int64? = nil
    ) {
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymbolicLink = isSymbolicLink
        self.size = size
    }

    public var isExpandable: Bool { isDirectory && !isPackage }

    public func describesSameItem(as other: FileEntry) -> Bool {
        name == other.name && url == other.url && isDirectory == other.isDirectory && isPackage == other.isPackage
            && isSymbolicLink == other.isSymbolicLink
    }
}

public enum FileNameOrdering {
    public static func areInIncreasingOrder(_ lhs: FileEntry, _ rhs: FileEntry) -> Bool {
        if lhs.isExpandable != rhs.isExpandable { return lhs.isExpandable }
        return areInIncreasingOrder(lhs.name, rhs.name)
    }

    public static func areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool {
        switch lhs.localizedStandardCompare(rhs) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: lhs < rhs
        }
    }

    public static func sorted(_ entries: [FileEntry]) -> [FileEntry] {
        entries.sorted(by: areInIncreasingOrder)
    }
}

public enum FileListing {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey, .isRegularFileKey, .fileSizeKey,
    ]
    private static let targetKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isRegularFileKey, .fileSizeKey,
    ]

    public static func entries(in directory: URL, showsHidden: Bool) -> [FileEntry]? {
        guard
            let urls = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys, options: showsHidden ? [] : [.skipsHiddenFiles])
        else { return nil }
        return FileNameOrdering.sorted(urls.map(entry(for:)))
    }

    public static func entry(for url: URL) -> FileEntry {
        let values = try? url.resourceValues(forKeys: Set(keys))
        let isLink = values?.isSymbolicLink == true
        let described = isLink ? try? url.resolvingSymlinksInPath().resourceValues(forKeys: targetKeys) : values
        let size = described?.isRegularFile == true ? described?.fileSize.map(Int64.init) : nil
        return FileEntry(
            name: url.lastPathComponent, url: url, isDirectory: described?.isDirectory ?? false,
            isPackage: described?.isPackage ?? false, isSymbolicLink: isLink, size: size)
    }

    public static func resolvedPath(of url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    public static func resolvedPath(of entry: FileEntry, inResolvedParent parent: String) -> String {
        guard !entry.isSymbolicLink else { return resolvedPath(of: entry.url) }
        return parent == "/" ? "/" + entry.name : parent + "/" + entry.name
    }
}
