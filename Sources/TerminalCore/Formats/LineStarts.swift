import Foundation

public struct LineStarts: Equatable, Sendable {
    private static let lineFeed: unichar = 0x0A
    private static let chunkLength = 16 * 1024

    public private(set) var starts: [Int] = [0]
    public private(set) var length = 0

    public init() {}

    public init(_ string: NSString) {
        length = string.length
        starts = [0] + Self.lineFeedOffsets(in: string, range: NSRange(location: 0, length: string.length))
    }

    public var count: Int { starts.count }

    public var displayLineCount: Int {
        guard length > 0 else { return 0 }
        return starts.last == length ? starts.count - 1 : starts.count
    }

    public func line(containing offset: Int) -> Int {
        var low = 0
        var high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= offset {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    public func range(ofLine line: Int) -> NSRange? {
        guard line >= 0, line < starts.count else { return nil }
        let start = starts[line]
        let end = line + 1 < starts.count ? starts[line + 1] - 1 : length
        return NSRange(location: start, length: max(0, end - start))
    }

    public mutating func update(editedRange: NSRange, changeInLength delta: Int, in string: NSString) {
        let oldStart = editedRange.location
        let oldEnd = editedRange.location + editedRange.length - delta
        let firstAffected = firstIndex(greaterThan: oldStart)
        let firstAfter = firstIndex(greaterThan: oldEnd)
        let inserted = Self.lineFeedOffsets(in: string, range: editedRange)
        starts.replaceSubrange(firstAffected..<firstAfter, with: inserted)
        if delta != 0 {
            let tail = firstAffected + inserted.count
            starts.withUnsafeMutableBufferPointer { buffer in
                for index in tail..<buffer.count {
                    buffer[index] += delta
                }
            }
        }
        length = string.length
    }

    private func firstIndex(greaterThan offset: Int) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    private static func lineFeedOffsets(in string: NSString, range: NSRange) -> [Int] {
        var offsets: [Int] = []
        var buffer = [unichar](repeating: 0, count: chunkLength)
        var location = range.location
        let end = range.location + range.length
        while location < end {
            let length = min(chunkLength, end - location)
            buffer.withUnsafeMutableBufferPointer { pointer in
                guard let base = pointer.baseAddress else { return }
                string.getCharacters(base, range: NSRange(location: location, length: length))
                for index in 0..<length where pointer[index] == lineFeed {
                    offsets.append(location + index + 1)
                }
            }
            location += length
        }
        return offsets
    }
}
