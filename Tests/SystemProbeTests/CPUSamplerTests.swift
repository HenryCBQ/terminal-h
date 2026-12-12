import Foundation
import Testing
@testable import SystemProbe

struct CPUSamplerTests {
    @Test func theFirstSampleReportsUsageSinceBoot() throws {
        let usage = try #require(CPUSampler().sample())
        #expect((0...1).contains(usage.total))
        #expect(usage.perCore.count == ProcessInfo.processInfo.activeProcessorCount)
    }

    @Test func aSecondSampleReportsOneFractionPerCore() throws {
        let sampler = CPUSampler()
        _ = sampler.sample()
        let deadline = Date().addingTimeInterval(0.05)
        var spin = 0
        while Date() < deadline { spin &+= 1 }
        let usage = try #require(sampler.sample())
        #expect(spin > 0)
        #expect(usage.perCore.count == ProcessInfo.processInfo.activeProcessorCount)
        #expect(usage.perCore.allSatisfy { (0...1).contains($0) })
        #expect((0...1).contains(usage.total))
    }
}
