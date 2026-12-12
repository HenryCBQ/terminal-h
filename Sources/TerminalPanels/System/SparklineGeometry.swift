import CoreGraphics

enum SparklineGeometry {
    static func points(for values: [Double], capacity: Int, maximum: Double, in rect: CGRect) -> [CGPoint] {
        guard !values.isEmpty, rect.width > 0, rect.height > 0 else { return [] }
        let slots = max(capacity, values.count, 2)
        let step = rect.width / CGFloat(slots - 1)
        let last = values.count - 1
        return values.enumerated().map { index, value in
            let fraction = maximum > 0 && value.isFinite ? min(max(value / maximum, 0), 1) : 0
            return CGPoint(
                x: rect.maxX - CGFloat(last - index) * step,
                y: rect.minY + CGFloat(fraction) * rect.height)
        }
    }
}
