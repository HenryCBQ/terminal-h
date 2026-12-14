import Testing

@testable import TerminalCore

struct TabStripLayoutTests {
    private func layout(_ count: Int, width: Double = 600) -> TabStripLayout {
        TabStripLayout(count: count, visibleWidth: width, minimum: 60, maximum: 220, spacing: 4)
    }

    @Test func fewTabsUseTheMaximumWidth() {
        let strip = layout(2)
        #expect(strip.tabWidth == 220)
        #expect(!strip.overflows)
    }

    @Test func tabsShrinkBeforeOverflowing() {
        let strip = layout(8)
        #expect(strip.tabWidth < 220)
        #expect(strip.tabWidth >= 60)
        #expect(!strip.overflows)
        #expect(strip.contentWidth <= 600.5)
    }

    @Test func manyTabsOverflowAtTheMinimumWidth() {
        let strip = layout(20)
        #expect(strip.tabWidth == 60)
        #expect(strip.overflows)
        #expect(strip.maximumOffset == strip.contentWidth - 600)
    }

    @Test func revealingATabScrollsJustEnough() {
        let strip = layout(20)
        let last = strip.offset(revealing: 19, from: 0)
        #expect(last == strip.maximumOffset)
        #expect(strip.offset(revealing: 0, from: last) == 0)
        let middle = strip.offset(revealing: 5, from: 0)
        #expect(middle == 0)
        #expect(strip.offset(revealing: 3, from: 300) == 3 * 64)
    }

    @Test func offsetsAreClampedAndIndicesFound() {
        let strip = layout(20)
        #expect(strip.clamped(-50) == 0)
        #expect(strip.clamped(10_000) == strip.maximumOffset)
        #expect(strip.index(atContentX: 0) == 0)
        #expect(strip.index(atContentX: 64 * 4 + 10) == 4)
        #expect(strip.index(atContentX: 99_999) == 19)
        #expect(layout(2).maximumOffset == 0)
    }
}
