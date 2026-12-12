import Foundation

struct FileLoadPlan: Equatable {
    static let largeFileThreshold: Int64 = 50 * 1024 * 1024
    static let truncatedLength = 2 * 1024 * 1024
    static let fullHighlightLimit = 2 * 1024 * 1024

    let readLength: Int?
    let isTruncated: Bool

    static func plan(fileSize: Int64, kind: ViewerKind) -> FileLoadPlan {
        guard kind.isTextual, fileSize > largeFileThreshold else {
            return FileLoadPlan(readLength: nil, isTruncated: false)
        }
        return FileLoadPlan(readLength: truncatedLength, isTruncated: true)
    }

    static func read(_ url: URL, plan: FileLoadPlan) throws -> Data {
        guard let length = plan.readLength else { return try Data(contentsOf: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: length) ?? Data()
        return wholeLines(of: data)
    }

    static func wholeLines(of data: Data) -> Data {
        guard let lastLineFeed = data.lastIndex(of: UInt8(ascii: "\n")) else { return data }
        return data[data.startIndex...lastLineFeed]
    }

    static func sample(of url: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: BinarySniffer.sniffLength)) ?? Data()
    }
}
