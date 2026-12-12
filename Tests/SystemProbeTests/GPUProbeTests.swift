import Testing

@testable import SystemProbe

struct GPUProbeTests {
    @Test func readsTheGPUOrReportsNothing() {
        guard let status = GPUProbe.status() else { return }
        #expect((0...1).contains(status.utilization))
        #expect(status.rendererUtilization.map { (0...1).contains($0) } ?? true)
        #expect(status.tilerUtilization.map { (0...1).contains($0) } ?? true)
        #expect(status.coreCount.map { $0 > 0 } ?? true)
        #expect(status.name.map { !$0.isEmpty } ?? true)
    }

    @Test func parsesPerformanceStatistics() throws {
        let statistics: [String: Any] = [
            GPUProbe.Key.device: 17, GPUProbe.Key.renderer: 16, GPUProbe.Key.tiler: 140,
            GPUProbe.Key.memoryInUse: 341_344_256, GPUProbe.Key.memoryAllocated: 0,
        ]
        let status = try #require(GPUProbe.status(statistics: statistics, name: "Apple M4", coreCount: 10))
        #expect(status.utilization == 0.17)
        #expect(status.rendererUtilization == 0.16)
        #expect(status.tilerUtilization == 1)
        #expect(status.memoryInUse == 341_344_256)
        #expect(status.memoryAllocated == nil)
        #expect(status.name == "Apple M4")
        #expect(status.coreCount == 10)
    }

    @Test func statisticsWithoutDeviceUtilizationAreIgnored() {
        #expect(GPUProbe.status(statistics: [GPUProbe.Key.renderer: 10], name: nil, coreCount: nil) == nil)
        #expect(GPUProbe.status(statistics: [GPUProbe.Key.device: 5], name: nil, coreCount: 0)?.coreCount == nil)
    }
}
