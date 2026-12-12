import CoreGraphics
import Testing

@testable import TerminalPanels

struct SparklineGeometryTests {
    private let rect = CGRect(x: 0, y: 0, width: 100, height: 10)

    @Test func alignsNewestSampleToTheRightEdge() {
        let points = SparklineGeometry.points(for: [0, 0.5, 1], capacity: 11, maximum: 1, in: rect)
        #expect(points.map(\.x) == [80, 90, 100])
        #expect(points.map(\.y) == [0, 5, 10])
    }

    @Test func fillsTheWidthWhenFull() {
        let points = SparklineGeometry.points(for: [1, 1, 1, 1, 1], capacity: 5, maximum: 2, in: rect)
        #expect(points.first?.x == 0)
        #expect(points.last?.x == 100)
        #expect(points.allSatisfy { $0.y == 5 })
    }

    @Test func clampsOutOfRangeValues() {
        let points = SparklineGeometry.points(for: [-1, 3, .nan], capacity: 3, maximum: 1, in: rect)
        #expect(points.map(\.y) == [0, 10, 0])
    }

    @Test func handlesEmptyInputAndZeroMaximum() {
        #expect(SparklineGeometry.points(for: [], capacity: 60, maximum: 1, in: rect).isEmpty)
        #expect(SparklineGeometry.points(for: [5], capacity: 60, maximum: 0, in: rect) == [CGPoint(x: 100, y: 0)])
        #expect(SparklineGeometry.points(for: [1], capacity: 60, maximum: 1, in: .zero).isEmpty)
    }

    @Test func historyKeepsTheLatestSamples() {
        var history = SampleHistory(capacity: 3)
        [1, 2, 3, 4, .infinity].forEach { history.append($0) }
        #expect(history.values == [3, 4, 0])
        #expect(history.maximum == 4)
    }
}
