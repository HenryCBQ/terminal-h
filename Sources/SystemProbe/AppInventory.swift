import Foundation

public struct InstalledApp: Equatable, Sendable {
    public let name: String
    public let bundleIdentifier: String?
    public let version: String?
    public let path: String

    public init(name: String, bundleIdentifier: String?, version: String?, path: String) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.path = path
    }
}

public enum AppInventory {
    private static let appExtension = "app"

    public static let defaultDirectories: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
    ]

    public static func scan(_ directories: [URL]) -> [InstalledApp] {
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for directory in directories {
            for child in children(of: directory) {
                if child.pathExtension == appExtension {
                    append(child, to: &apps, seen: &seen)
                } else if isPlainDirectory(child) {
                    for nested in children(of: child) where nested.pathExtension == appExtension {
                        append(nested, to: &apps, seen: &seen)
                    }
                }
            }
        }
        return apps.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
    }

    public static func size(of path: String) -> UInt64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        let root = URL(fileURLWithPath: path)
        if let values = try? root.resourceValues(forKeys: Set(keys)), values.isRegularFile == true {
            return allocatedSize(values)
        }
        guard
            let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return 0 }
        var total: UInt64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else {
                continue
            }
            total += allocatedSize(values)
        }
        return total
    }

    private static func allocatedSize(_ values: URLResourceValues) -> UInt64 {
        UInt64(max(0, values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0))
    }

    private static func children(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles]))
            ?? []
    }

    private static func isPlainDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return false }
        return values.isDirectory == true && values.isPackage != true
    }

    private static func append(_ url: URL, to apps: inout [InstalledApp], seen: inout Set<String>) {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard seen.insert(path).inserted else { return }
        apps.append(app(at: url, path: path))
    }

    private static func app(at url: URL, path: String) -> InstalledApp {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        let plist =
            (try? Data(contentsOf: plistURL)).flatMap {
                try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
            } ?? [:]
        let fallback = url.deletingPathExtension().lastPathComponent
        let name =
            [plist["CFBundleDisplayName"], plist["CFBundleName"]]
            .compactMap { $0 as? String }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? fallback
        return InstalledApp(
            name: name, bundleIdentifier: plist["CFBundleIdentifier"] as? String,
            version: plist["CFBundleShortVersionString"] as? String, path: path)
    }
}
