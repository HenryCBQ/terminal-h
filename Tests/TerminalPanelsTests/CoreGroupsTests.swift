import Testing

@testable import SystemProbe
@testable import TerminalPanels

struct CoreGroupsTests {
    @Test func groupsConsecutiveCoresOfTheSameKind() {
        let kinds: [CoreKind] = [.efficiency, .efficiency, .performance, .performance, .performance]
        let runs = CoreGroups.runs(kinds)
        #expect(runs.map(\.kind) == [.efficiency, .performance])
        #expect(runs.map(\.count) == [2, 3])
        #expect(CoreGroups.groupStarts(kinds) == [2])
    }

    @Test func aSingleKindHasNoBreaks() {
        #expect(CoreGroups.groupStarts([.performance, .performance]).isEmpty)
        #expect(CoreGroups.groupStarts([]).isEmpty)
        #expect(CoreGroups.runs([]).isEmpty)
    }
}
