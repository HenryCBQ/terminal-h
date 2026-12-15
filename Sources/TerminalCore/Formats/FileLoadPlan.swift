import Foundation

public struct FileLoadPlan: Equatable, Sendable {
    public static let largeFileThreshold: Int64 = 50 * 1024 * 1024
    public static let truncatedLength = 2 * 1024 * 1024
    public static let fullHighlightLimit = 2 * 1024 * 1024
    public static let truncatedTableLength = 32 * 1024 * 1024

    public let readLength: Int?
    public let isTruncated: Bool

    public init(readLength: Int?, isTruncated: Bool) {
        self.readLength = readLength
        self.isTruncated = isTruncated
    }

    public static func plan(fileSize: Int64, isTextual: Bool, truncatedLength: Int = truncatedLength)
        -> FileLoadPlan
    {
        guard isTextual, fileSize > largeFileThreshold else {
            return FileLoadPlan(readLength: nil, isTruncated: false)
        }
        return FileLoadPlan(readLength: truncatedLength, isTruncated: true)
    }

    public static func read(_ url: URL, plan: FileLoadPlan) throws -> Data {
        guard let length = plan.readLength else { return try Data(contentsOf: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: length) ?? Data()
        return wholeLines(of: data)
    }

    public static func wholeLines(of data: Data) -> Data {
        guard let lastLineFeed = data.lastIndex(of: UInt8(ascii: "\n")) else { return data }
        return data[data.startIndex...lastLineFeed]
    }

    public static func sample(of url: URL, length: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: length)) ?? Data()
    }
}
