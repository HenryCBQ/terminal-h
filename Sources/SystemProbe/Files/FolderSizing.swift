import Foundation

public struct FolderSize: Equatable, Sendable {
    public let bytes: Int64
    public let isPartial: Bool

    public init(bytes: Int64, isPartial: Bool) {
        self.bytes = bytes
        self.isPartial = isPartial
    }
}

public enum FolderSizing {
    public static let itemLimit = 150_000
    private static let cancellationStride = 2048
    private static let keys: Set<URLResourceKey> = [
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey,
    ]
    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.zeroPadsFractionDigits = false
        return formatter
    }()
    private static let formatterLock = NSLock()

    public static func measure(_ url: URL, itemLimit: Int = itemLimit, isCancelled: () -> Bool = { false })
        -> FolderSize?
    {
        guard
            let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true })
        else { return nil }
        var total: Int64 = 0
        var count = 0
        for case let item as URL in enumerator {
            count += 1
            if count > itemLimit || (count % cancellationStride == 0 && isCancelled()) {
                return FolderSize(bytes: total, isPartial: true)
            }
            guard let values = try? item.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return FolderSize(bytes: total, isPartial: false)
    }

    public static func format(_ bytes: Int64, isPartial: Bool = false) -> String {
        formatterLock.lock()
        let text = bytes == 0 ? "0 KB" : formatter.string(fromByteCount: bytes)
        formatterLock.unlock()
        return isPartial ? "> " + text : text
    }
}
