import Testing

@testable import TerminalEngine

struct VTScrollbarGeometryTests {
    private func geometry(offset: Int, total: Int = 1_000, length: Int = 100) -> VTScrollbarGeometry {
        VTScrollbarGeometry(height: 408, scrollbar: VTScrollbar(total: total, offset: offset, length: length))
    }

    @Test func aTerminalWithoutHistoryIsNotScrollable() {
        #expect(!geometry(offset: 0, total: 100, length: 100).isScrollable)
    }

    @Test func theThumbIsProportionalAndFollowsTheOffset() {
        #expect(geometry(offset: 0).thumbHeight == 40)
        #expect(geometry(offset: 0).thumbTop == 4)
        #expect(geometry(offset: 900).thumbTop == 364)
    }

    @Test func aTinyThumbKeepsAMinimumHeight() {
        #expect(geometry(offset: 0, total: 1_000_000).thumbHeight == VTScrollbarGeometry.minimumThumbHeight)
    }

    @Test func draggingTheThumbMapsBackToTheSameOffset() {
        for offset in [0, 1, 450, 899, 900] {
            let current = geometry(offset: offset)
            #expect(current.offset(forThumbTop: current.thumbTop) == offset)
        }
    }

    @Test func draggingPastTheEndsClamps() {
        #expect(geometry(offset: 300).offset(forThumbTop: -500) == 0)
        #expect(geometry(offset: 300).offset(forThumbTop: 5_000) == 900)
    }

    @Test func clickingTheTrackCentersTheThumbThere() {
        let current = geometry(offset: 0)
        #expect(current.offset(centeringThumbAt: 204) == 450)
        #expect(current.thumbContains(y: 20))
        #expect(!current.thumbContains(y: 200))
    }
}
