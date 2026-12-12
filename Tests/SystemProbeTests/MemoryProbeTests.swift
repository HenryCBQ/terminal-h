import Testing
@testable import SystemProbe

struct MemoryProbeTests {
    @Test func readsTheMachineMemory() throws {
        let status = try #require(MemoryProbe.status())
        #expect(status.total > 0)
        #expect(status.used <= status.total)
        #expect(status.app > 0)
        #expect(status.wired > 0)
        #expect(status.used >= status.wired)
    }
}
