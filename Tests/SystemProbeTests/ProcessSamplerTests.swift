import Darwin
import Testing
@testable import SystemProbe

struct ProcessSamplerTests {
    @Test func listsTheCurrentProcess() throws {
        let sampler = ProcessSampler()
        _ = sampler.sample()
        let entries = sampler.sample()
        let current = try #require(entries.first { $0.pid == getpid() })
        #expect(current.memory > 0)
        #expect(current.threads > 0)
        #expect(current.parentPID == getppid())
        #expect(!current.name.isEmpty)
        #expect(!current.user.isEmpty)
        #expect(current.cpu >= 0)
        #expect(current.uid == getuid())
        #expect(current.path.hasPrefix("/"))
        #expect(current.path.hasSuffix("/" + current.name))
    }

    @Test func listsProcessesOfOtherUsers() {
        let entries = ProcessSampler().sample()
        #expect(entries.contains { $0.pid == 1 })
        #expect(Set(entries.map(\.pid)).count == entries.count)
    }
}
