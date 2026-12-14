import Darwin
import SystemProbe
import Testing

@testable import TerminalPanels

struct ProcessFeedSourceTests {
    private final class Probes {
        var now: Double = 0
        var trafficCalls = 0
        var portCalls = 0
    }

    private func makeSource(_ probes: Probes) -> ProcessFeedSource {
        ProcessFeedSource(
            sampleTraffic: {
                probes.trafficCalls += 1
                return [getpid(): ProcessTraffic(received: 10, sent: 5), 999_999: ProcessTraffic(received: 1, sent: 1)]
            },
            listPorts: { pids in
                probes.portCalls += 1
                return pids.contains(getpid()) ? [getpid(): [NetworkPort(8080)]] : [:]
            },
            clock: { probes.now })
    }

    @Test func probesPortsAndTrafficOnTheirOwnIntervalsAndKeepTheLastValues() {
        let probes = Probes()
        let source = makeSource(probes)
        let first = source.sample()
        #expect(first.ports[getpid()] == [NetworkPort(8080)])
        #expect(first.traffic[getpid()]?.total == 15)
        #expect(first.traffic[999_999] == nil)
        probes.now = 2
        let second = source.sample()
        #expect(probes.portCalls == 1)
        #expect(probes.trafficCalls == 1)
        #expect(second.ports[getpid()] == [NetworkPort(8080)])
        #expect(second.traffic[getpid()]?.total == 15)
        probes.now = ProcessFeedSource.portInterval + 1
        _ = source.sample()
        #expect(probes.portCalls == 2)
        #expect(probes.trafficCalls == 2)
    }

    @Test func aForcedPortProbeRunsOnTheNextSample() {
        let probes = Probes()
        let source = makeSource(probes)
        _ = source.sample()
        source.forcesPorts = true
        _ = source.sample()
        #expect(probes.portCalls == 2)
        #expect(!source.forcesPorts)
    }
}
