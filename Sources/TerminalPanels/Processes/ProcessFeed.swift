import Foundation
import SystemProbe

struct ProcessFeedSample {
    let entries: [ProcessEntry]
    let ports: [Int32: [NetworkPort]]
    let traffic: [Int32: ProcessTraffic]
}

final class ProcessFeedSource {
    static let portInterval: TimeInterval = 5
    static let trafficInterval: TimeInterval = 5

    private let sampler = ProcessSampler()
    private let sampleTraffic: () -> [Int32: ProcessTraffic]?
    private let listPorts: ([Int32]) -> [Int32: [NetworkPort]]
    private let clock: () -> TimeInterval
    private let user = getuid()
    private var lastPortSample: TimeInterval?
    private var lastTrafficSample: TimeInterval?
    private var ports: [Int32: [NetworkPort]] = [:]
    private var traffic: [Int32: ProcessTraffic] = [:]
    var forcesPorts = false

    init(
        sampleTraffic: @escaping () -> [Int32: ProcessTraffic]?,
        listPorts: @escaping ([Int32]) -> [Int32: [NetworkPort]] = ListeningPortProbe.listeningPorts(of:),
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.sampleTraffic = sampleTraffic
        self.listPorts = listPorts
        self.clock = clock
    }

    convenience init() {
        let trafficSampler = ProcessTrafficSampler()
        self.init(sampleTraffic: trafficSampler.sample)
    }

    func sample() -> ProcessFeedSample {
        let entries = sampler.sample()
        let now = clock()
        if forcesPorts || lastPortSample.map({ now - $0 >= Self.portInterval }) ?? true {
            forcesPorts = false
            lastPortSample = now
            ports = listPorts(entries.filter { $0.uid == user }.map(\.pid))
        }
        if lastTrafficSample.map({ now - $0 >= Self.trafficInterval }) ?? true {
            lastTrafficSample = now
            if let rates = sampleTraffic() { traffic = rates }
        }
        let alive = Set(entries.map(\.pid))
        return ProcessFeedSample(
            entries: entries, ports: ports.filter { alive.contains($0.key) },
            traffic: traffic.filter { alive.contains($0.key) })
    }
}
