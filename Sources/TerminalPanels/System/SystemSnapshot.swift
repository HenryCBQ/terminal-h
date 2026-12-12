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

    func sample() -> SystemSnapshot {
        let slow = tick % Self.slowEvery == 0
        tick += 1
        return SystemSnapshot(
            includesSlowProbes: slow, cpu: cpu.sample(), memory: MemoryProbe.status(), gpu: GPUProbe.status(),
            network: network.sample(),
            disks: slow ? DiskProbe.volumes() : nil, battery: slow ? BatteryProbe.status() : nil,
            summary: slow ? SystemInfoProbe.summary() : nil)
    }
}
