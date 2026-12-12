import Foundation

enum FileListing {
    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey]

    static func entries(in directory: URL, showsHidden: Bool) -> [FileEntry]? {
        guard
            let urls = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys, options: showsHidden ? [] : [.skipsHiddenFiles])
        else { return nil }
        return FileNameOrdering.sorted(urls.map(entry(for:)))
    }

    static func entry(for url: URL) -> FileEntry {
        let values = try? url.resourceValues(forKeys: Set(keys))
        var isDirectory = values?.isDirectory ?? false
        var isPackage = values?.isPackage ?? false
        if values?.isSymbolicLink == true {
            let target = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            isDirectory = target?.isDirectory ?? false
            isPackage = target?.isPackage ?? false
        }
        return FileEntry(name: url.lastPathComponent, url: url, isDirectory: isDirectory, isPackage: isPackage)
    }
}
