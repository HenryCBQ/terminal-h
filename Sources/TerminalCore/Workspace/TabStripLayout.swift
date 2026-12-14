import Foundation

public struct TabStripLayout: Equatable, Sendable {
    public let tabWidth: Double
    public let spacing: Double
    public let count: Int
    public let visibleWidth: Double

    public init(count: Int, visibleWidth: Double, minimum: Double, maximum: Double, spacing: Double) {
        self.count = count
        self.spacing = spacing
        self.visibleWidth = max(visibleWidth, 0)
        let slots = Double(max(count, 1))
        let fitting = (self.visibleWidth - spacing * (slots - 1)) / slots
        tabWidth = min(max(fitting, minimum), maximum)
    }

    public var stride: Double { tabWidth + spacing }

    public var contentWidth: Double {
        count == 0 ? 0 : Double(count) * tabWidth + Double(count - 1) * spacing
    }

    public var overflows: Bool { contentWidth > visibleWidth + 0.5 }

    public var maximumOffset: Double { max(contentWidth - visibleWidth, 0) }

    public func clamped(_ offset: Double) -> Double {
        min(max(offset, 0), maximumOffset)
    }

    public func offset(revealing index: Int, from offset: Double) -> Double {
        guard count > 0, index >= 0, index < count else { return clamped(offset) }
        let start = Double(index) * stride
        let end = start + tabWidth
        var result = offset
        if start < result { result = start }
        if end > result + visibleWidth { result = end - visibleWidth }
        return clamped(result)
    }

    public func index(atContentX x: Double) -> Int {
        guard count > 0 else { return 0 }
        return min(max(Int((x / stride).rounded(.down)), 0), count - 1)
    }
}
