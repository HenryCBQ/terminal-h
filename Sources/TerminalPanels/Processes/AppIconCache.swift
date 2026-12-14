import AppKit
import TerminalCore

final class AppIconCache {
    private let size: NSSize
    private var icons: [String: NSImage] = [:]

    init(size: CGFloat) {
        self.size = NSSize(width: size, height: size)
    }

    func icon(for bundle: AppBundle) -> NSImage {
        if let cached = icons[bundle.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: bundle.path)
        image.size = size
        icons[bundle.path] = image
        return image
    }
}
