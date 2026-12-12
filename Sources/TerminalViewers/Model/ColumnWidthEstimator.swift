import Foundation

enum ColumnWidthEstimator {
    static let sampleSize = 200
    static let minimumWidth: CGFloat = 60
    static let maximumWidth: CGFloat = 360
    static let padding: CGFloat = 18

    static func widths(
        header: [String]?, sample: ArraySlice<[String]>, columnCount: Int, characterWidth: CGFloat
    ) -> [CGFloat] {
        var longest = [Int](repeating: 0, count: columnCount)
        if let header {
            for (column, title) in header.prefix(columnCount).enumerated() {
                longest[column] = title.count + 2
            }
        }
        for row in sample.prefix(sampleSize) {
            for (column, value) in row.prefix(columnCount).enumerated() where value.utf16.count > longest[column] {
                longest[column] = max(longest[column], value.count)
            }
        }
        return longest.map { clamp(CGFloat($0) * characterWidth + padding) }
    }

    static func clamp(_ width: CGFloat) -> CGFloat {
        min(maximumWidth, max(minimumWidth, width))
    }
}
