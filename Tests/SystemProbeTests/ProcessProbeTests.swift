import Darwin
import Testing
@testable import SystemProbe

struct ProcessProbeTests {
    @Test func namesTheCurrentProcess() throws {
        let name = try #require(ProcessProbe.name(of: getpid()))
        #expect(!name.isEmpty)
    }

    @Test func unknownProcessesHaveNoName() {
        #expect(ProcessProbe.name(of: 0) == nil)
        #expect(ProcessProbe.name(of: -1) == nil)
    }

    @Test func aDescriptorThatIsNotATerminalHasNoForegroundProcess() {
        var pipes: [Int32] = [0, 0]
        #expect(pipe(&pipes) == 0)
        defer { pipes.forEach { close($0) } }
        #expect(ProcessProbe.foregroundProcess(terminal: pipes[0], shell: getpid()) == nil)
    }

    @Test func reportsWhetherAProcessIsAlive() {
        #expect(ProcessProbe.isAlive(getpid()))
        #expect(!ProcessProbe.isAlive(0))
    }
}
