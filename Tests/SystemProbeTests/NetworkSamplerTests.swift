import Testing
@testable import SystemProbe

struct NetworkSamplerTests {
    @Test func needsTwoSamplesToReportRates() throws {
        let sampler = NetworkSampler()
        #expect(sampler.sample() == nil)
        let rates = try #require(sampler.sample())
        #expect(rates.receivedPerSecond >= 0)
        #expect(rates.sentPerSecond >= 0)
    }
}
