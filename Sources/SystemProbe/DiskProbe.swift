import Foundation

public struct DiskStatus: Equatable, Sendable {
    public let name: String
    public let mountPath: String
    public let total: UInt64
    public let available: UInt64

    public init(name: String, mountPath: String, total: UInt64, available: UInt64) {
        self.name = name
        self.mountPath = mountPath
        self.total = total
        self.available = available
    }
}

public enum DiskProbe {
    private static let rootPath = "/"
    private static let systemVolumesPrefix = "/System/Volumes/"
    private static let keys: [URLResourceKey] = [
        .volumeNameKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsReadOnlyKey,
        .volumeIsBrowsableKey,
    ]

    public static func volumes() -> [DiskStatus] {
        let urls =
            FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes])
            ?? []
        var seen = Set<String>()
        let statuses = urls.compactMap { url -> DiskStatus? in
            let path = url.standardizedFileURL.path
            guard !path.hasPrefix(systemVolumesPrefix), seen.insert(path).inserted,
                let values = try? url.resourceValues(forKeys: Set(keys)),
                values.volumeIsBrowsable != false,
                let total = values.volumeTotalCapacity, total > 0
            else { return nil }
            let important = values.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            let plain = values.volumeAvailableCapacity.map { UInt64(max(0, $0)) }
            let available = min(UInt64(total), max(important ?? 0, plain ?? 0))
            let name = values.volumeLocalizedName ?? values.volumeName ?? url.lastPathComponent
            return DiskStatus(name: name, mountPath: path, total: UInt64(total), available: available)
        }
        return statuses.filter { $0.mountPath == rootPath } + statuses.filter { $0.mountPath != rootPath }
    }
}
