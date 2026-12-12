import Foundation

struct FolderSize: Equatable, Sendable {
    let bytes: Int64
    let isPartial: Bool
}

enum FolderSizing {
    static let itemLimit = 150_000
    static let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]

    static func measure(_ url: URL, itemLimit: Int = itemLimit, isCancelled: () -> Bool = { false }) -> FolderSize? {
        guard
            let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true })
        else { return nil }
        var total: Int64 = 0
        var count = 0
        for case let item as URL in enumerator {
            count += 1
            if count > itemLimit || (count % 2048 == 0 && isCancelled()) {
                return FolderSize(bytes: total, isPartial: true)
            }
            guard let values = try? item.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return FolderSize(bytes: total, isPartial: false)
    }

    static func fileSize(_ url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
            values.isRegularFile == true, let size = values.fileSize
        else { return nil }
        return Int64(size)
    }

    static func format(_ bytes: Int64, isPartial: Bool = false) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.zeroPadsFractionDigits = false
        let text = bytes == 0 ? "0 KB" : formatter.string(fromByteCount: bytes)
        return isPartial ? "> " + text : text
    }
}

final class FolderSizeCache {
    private let queue = DispatchQueue(label: "terminal-h.sidebar.folder-size", qos: .utility)
    private var sizes: [String: FolderSize] = [:]
    private var pending: Set<String> = []
    private var order: [String] = []
    private var generation = 0
    private var running = false
    var onMeasured: ((String) -> Void)?

    func size(of path: String) -> FolderSize? { sizes[path] }

    func request(_ path: String) {
        guard sizes[path] == nil, !pending.contains(path) else { return }
        pending.insert(path)
        order.append(path)
        runNext()
    }

    func invalidate(under path: String) {
        let prefix = path.hasSuffix("/") ? path : path + "/"
        sizes = sizes.filter { key, _ in !(key == path || key.hasPrefix(prefix) || prefix.hasPrefix(key + "/")) }
    }

    func reset() {
        generation += 1
        sizes.removeAll()
        pending.removeAll()
        order.removeAll()
        running = false
    }

    private func runNext() {
        guard !running, !order.isEmpty else { return }
        running = true
        let path = order.removeFirst()
        let generation = generation
        let isCurrent: () -> Bool = { [weak self] in
            var current = false
            DispatchQueue.main.sync { current = self?.generation == generation }
            return current
        }
        queue.async { [weak self] in
            let size = FolderSizing.measure(URL(fileURLWithPath: path), isCancelled: { !isCurrent() })
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.running = false
                self.pending.remove(path)
                if let size { self.sizes[path] = size }
                self.onMeasured?(path)
                self.runNext()
            }
        }
    }
}
