import Foundation
import Testing

@testable import TerminalViewers

struct ColumnWidthEstimatorTests {
    @Test func widthsFollowTheLongestSampledValueWithinBounds() {
        let sample: ArraySlice<[String]> = [
            ["a", String(repeating: "x", count: 20), String(repeating: "y", count: 500)]
        ]
        let widths = ColumnWidthEstimator.widths(
            header: ["id", "nombre", "notas"], sample: sample, columnCount: 4, characterWidth: 7)
        #expect(widths[0] == ColumnWidthEstimator.minimumWidth)
        #expect(widths[1] == 20 * 7 + ColumnWidthEstimator.padding)
        #expect(widths[2] == ColumnWidthEstimator.maximumWidth)
        #expect(widths[3] == ColumnWidthEstimator.minimumWidth)
    }

    @Test func onlyTheFirstRowsAreSampled() {
        var rows = Array(repeating: ["corto"], count: ColumnWidthEstimator.sampleSize)
        rows.append([String(repeating: "z", count: 40)])
        let widths = ColumnWidthEstimator.widths(header: nil, sample: rows[...], columnCount: 1, characterWidth: 3)
        #expect(widths == [ColumnWidthEstimator.minimumWidth])
    }
}
