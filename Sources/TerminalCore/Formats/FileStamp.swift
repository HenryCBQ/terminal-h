import Foundation

public struct FileStamp: Equatable, Sendable {
    public static let contentHashLimit: Int64 = 1 << 20

    public let modificationDate: Date?
    public let size: Int64
    public let inode: UInt64?
    public let contentHash: UInt64?

    public init(modificationDate: Date?, size: Int64, inode: UInt64? = nil, contentHash: UInt64? = nil) {
        self.modificationDate = modificationDate
        self.size = size
        self.inode = inode
        self.contentHash = contentHash
    }

    public static func read(_ url: URL) -> FileStamp? {
        let target = url.resolvingSymlinksInPath()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: target.path),
            (attributes[.type] as? FileAttributeType) != .typeSymbolicLink
        else { return nil }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        let isRegular = (attributes[.type] as? FileAttributeType) == .typeRegular
        let hash =
            isRegular && size < contentHashLimit
            ? (try? Data(contentsOf: target, options: .uncached)).map(Self.fingerprint) : nil
        return FileStamp(
            modificationDate: attributes[.modificationDate] as? Date, size: size, inode: inode, contentHash: hash)
    }

    public static func size(of url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    public static func fingerprint(_ data: Data) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in data {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

public enum DiskChangeReaction: Equatable, Sendable {
    case ignore
    case reload
    case warn
    case deleted
}

public enum DiskChangePolicy {
    public static func reaction(
        loaded: FileStamp?, current: FileStamp?, acknowledged: FileStamp?, hasLocalEdits: Bool
    ) -> DiskChangeReaction {
        guard let current else { return loaded == nil ? .ignore : .deleted }
        if current == loaded { return .ignore }
        guard hasLocalEdits else { return .reload }
        return current == acknowledged ? .ignore : .warn
    }

    public static func mustConfirmOverwrite(loaded: FileStamp?, current: FileStamp?) -> Bool {
        guard let current else { return false }
        return current != loaded
    }
}
