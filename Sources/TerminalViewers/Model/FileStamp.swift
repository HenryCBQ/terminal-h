import Foundation

struct FileStamp: Equatable {
    let modificationDate: Date?
    let size: Int64

    static func read(_ url: URL) -> FileStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        return FileStamp(modificationDate: attributes[.modificationDate] as? Date, size: size)
    }
}

enum DiskChangeReaction: Equatable {
    case ignore
    case reload
    case warn
    case deleted
}

enum DiskChangePolicy {
    static func reaction(
        loaded: FileStamp?, current: FileStamp?, acknowledged: FileStamp?, hasLocalEdits: Bool
    ) -> DiskChangeReaction {
        guard let current else { return loaded == nil ? .ignore : .deleted }
        if current == loaded { return .ignore }
        guard hasLocalEdits else { return .reload }
        return current == acknowledged ? .ignore : .warn
    }

    static func mustConfirmOverwrite(loaded: FileStamp?, current: FileStamp?) -> Bool {
        guard let current else { return false }
        return current != loaded
    }
}
