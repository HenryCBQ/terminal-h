import Testing

@testable import TerminalPanels

struct SystemSamplerTests {
    @Test func theFirstSampleDropsRatesThatWouldSpanSinceBoot() {
        let sampler = SystemSampler()
        let first = sampler.sample()
        #expect(first.cpu == nil)
        #expect(first.network == nil)
        #expect(first.includesSlowProbes)
        #expect(first.memory != nil)
        let second = sampler.sample()
        #expect(second.cpu != nil)
        #expect(!second.includesSlowProbes)
        #expect(second.disks == first.disks)
        #expect(second.summary == first.summary)
    }
}
