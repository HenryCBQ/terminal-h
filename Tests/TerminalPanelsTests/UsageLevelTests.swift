import Testing

@testable import TerminalPanels

struct UsageLevelTests {
    @Test func gradesCPUByThreshold() {
        #expect(UsageLevel.cpu(0) == .normal)
        #expect(UsageLevel.cpu(0.249) == .normal)
        #expect(UsageLevel.cpu(0.25) == .elevated)
        #expect(UsageLevel.cpu(0.69) == .elevated)
        #expect(UsageLevel.cpu(0.70) == .high)
        #expect(UsageLevel.cpu(3.5) == .high)
        #expect(UsageLevel.cpu(.nan) == .normal)
    }

    @Test func gradesMemoryByThreshold() {
        #expect(UsageLevel.memory(0) == .normal)
        #expect(UsageLevel.memory(999_999_999) == .normal)
        #expect(UsageLevel.memory(1_000_000_000) == .elevated)
        #expect(UsageLevel.memory(3_999_999_999) == .elevated)
        #expect(UsageLevel.memory(4_000_000_000) == .high)
    }
}
