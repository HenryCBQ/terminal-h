import AppKit
import SystemProbe

@MainActor
final class FileIconCache {
    private static let directoryKey = "/directory"
    private static let plainFileKey = "/file"
    private let size: NSSize
    private var icons: [String: NSImage] = [:]

    init(size: CGFloat) {
        self.size = NSSize(width: size, height: size)
    }

    func icon(for entry: FileEntry) -> NSImage {
        let key = Self.key(for: entry)
        if let cached = icons[key] { return cached }
        let image = NSWorkspace.shared.icon(forFile: entry.url.path)
        image.size = size
        icons[key] = image
        return image
    }

    private static func key(for entry: FileEntry) -> String {
        if entry.isPackage { return entry.url.path }
        if entry.isDirectory { return directoryKey }
        let fileExtension = entry.url.pathExtension.lowercased()
        return fileExtension.isEmpty ? plainFileKey : fileExtension
    }
}
