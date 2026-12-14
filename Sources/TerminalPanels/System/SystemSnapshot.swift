import Foundation
import SystemProbe

struct SystemSnapshot {
    var includesSlowProbes = false
    var cpu: CPUUsage?
    var memory: MemoryStatus?
    var gpu: GPUStatus?
    var network: NetworkRates?
    var disks: [DiskStatus]?
    var battery: BatteryStatus?
    var summary: SystemSummary?
}

final class SystemSampler {
    private static let slowEvery = 5

    private let cpu = CPUSampler()
    private let network = NetworkSampler()
    private var tick = 0
    private var disks: [DiskStatus]?
    private var battery: BatteryStatus?
    private var summary: SystemSummary?

    func sample() -> SystemSnapshot {
        let isFirst = tick == 0
        let refreshesSlowProbes = tick % Self.slowEvery == 0
        tick += 1
        let usage = cpu.sample()
        let rates = network.sample()
        if refreshesSlowProbes {
            disks = DiskProbe.volumes()
            battery = BatteryProbe.status()
            summary = SystemInfoProbe.summary()
        }
        return SystemSnapshot(
            includesSlowProbes: refreshesSlowProbes, cpu: isFirst ? nil : usage, memory: MemoryProbe.status(),
            gpu: GPUProbe.status(), network: isFirst ? nil : rates, disks: disks, battery: battery, summary: summary)
    }
}
