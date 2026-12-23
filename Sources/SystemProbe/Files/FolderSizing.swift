import Foundation

public struct FolderSize: Equatable, Sendable {
    public let bytes: Int64
    public let isPartial: Bool
    public let subfolders: [String: Int64]

    public init(bytes: Int64, isPartial: Bool, subfolders: [String: Int64] = [:]) {
        self.bytes = bytes
        self.isPartial = isPartial
        self.subfolders = subfolders
    }
}

public enum FolderSizing {
    public static let itemLimit = 400_000
    private static let cancellationStride = 2048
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
        guard FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        var total: Int64 = 0
        var count = 0
        var isPartial = false
        var subfolders: [String: Int64] = [:]
        var currentSubfolder: String?
        FileTreeWalk.walk(url.path, readsSizes: true, staysOnVolume: true) { entry in
            count += 1
            if count > itemLimit || (count % cancellationStride == 0 && isCancelled()) {
                isPartial = true
                currentSubfolder.map { _ = subfolders.removeValue(forKey: $0) }
                return .stop
            }
            if entry.level == 1 {
                currentSubfolder = entry.kind == .directory ? entry.path : nil
                if let currentSubfolder { subfolders[currentSubfolder] = 0 }
            } else if let currentSubfolder {
                subfolders[currentSubfolder, default: 0] += entry.allocatedBytes
            }
            total += entry.allocatedBytes
            return .proceed
        }
        return FolderSize(bytes: total, isPartial: isPartial, subfolders: subfolders)
    }

    public static func format(_ bytes: Int64, isPartial: Bool = false) -> String {
        formatterLock.lock()
        let text = bytes == 0 ? "0 KB" : formatter.string(fromByteCount: bytes)
        formatterLock.unlock()
        return isPartial ? "> " + text : text
    }
}
