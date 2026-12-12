import Testing

@testable import SystemProbe

struct ProcessTrafficSamplerTests {
    private let canned = """
        ,bytes_in,bytes_out,
        launchd.1,0,0,
        apsd.400,6586,21323,
        mDNSResponder.502,15784499,9693184,
        Brave Browser H.1577,16604423,332928,
        Claude Helper.6797,2754275,2140232,
        odd.name, with comma.88,10,20,
        broken line
        nopid,5,5,
        """

    @Test func parsesNettopCSVByPID() {
        let counters = ProcessTrafficSampler.parse(canned)
        #expect(counters[400] == TrafficCounters(received: 6586, sent: 21323))
        #expect(counters[1577] == TrafficCounters(received: 16_604_423, sent: 332_928))
        #expect(counters[6797] == TrafficCounters(received: 2_754_275, sent: 2_140_232))
        #expect(counters[1] == TrafficCounters(received: 0, sent: 0))
        #expect(counters[88] == TrafficCounters(received: 10, sent: 20))
        #expect(counters.count == 6)
    }

    @Test func ignoresHeadersEmptyOutputAndGarbage() {
        #expect(ProcessTrafficSampler.parse("").isEmpty)
        #expect(ProcessTrafficSampler.parse(",bytes_in,bytes_out,\n").isEmpty)
        #expect(ProcessTrafficSampler.parse("x.-3,1,1,\ny.abc,1,1,\n").isEmpty)
    }

    @Test func computesRatesFromDeltas() throws {
        let before: [Int32: TrafficCounters] = [
            10: TrafficCounters(received: 1000, sent: 500),
            11: TrafficCounters(received: 50, sent: 50),
            12: TrafficCounters(received: 900, sent: 900),
        ]
        let after: [Int32: TrafficCounters] = [
            10: TrafficCounters(received: 6000, sent: 1500),
            11: TrafficCounters(received: 50, sent: 50),
            12: TrafficCounters(received: 100, sent: 1900),
            13: TrafficCounters(received: 9000, sent: 9000),
        ]
        let rates = ProcessTrafficSampler.rates(from: before, to: after, elapsed: 5)
        let first = try #require(rates[10])
        #expect(first.received == 1000)
        #expect(first.sent == 200)
        #expect(first.total == 1200)
        #expect(rates[11] == nil)
        #expect(rates[12] == ProcessTraffic(received: 0, sent: 200))
        #expect(rates[13] == nil)
        #expect(ProcessTrafficSampler.rates(from: before, to: after, elapsed: 0).isEmpty)
    }

    @Test func samplesTheRunningMachine() {
        let sampler = ProcessTrafficSampler()
        #expect(sampler.sample() == nil)
        let second = sampler.sample()
        #expect(second.map { $0.values.allSatisfy { $0.received >= 0 && $0.sent >= 0 } } ?? true)
        sampler.reset()
        #expect(sampler.sample() == nil)
    }
}
