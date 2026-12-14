import Darwin
import Foundation
import Testing

@testable import SystemProbe

struct BoundedCommandTests {
    @Test func returnsTheOutputAndStatusOfAFinishedCommand() {
        let outcome = BoundedCommand.run(
            "/bin/sh", ["-c", "printf hola; exit 3"], environment: [:], until: Date().addingTimeInterval(5))
        #expect(outcome == .finished(status: 3, output: Data("hola".utf8)))
    }

    @Test func reportsAMissingExecutable() {
        let outcome = BoundedCommand.run(
            "/nonexistent/brew", [], environment: [:], until: Date().addingTimeInterval(1))
        #expect(outcome == .failedToStart)
    }

    @Test func killsTheWholeProcessGroupOnTimeout() throws {
        let start = Date()
        let outcome = BoundedCommand.run(
            "/bin/sh", ["-c", "sleep 30 & sleep 30"], environment: [:], until: Date().addingTimeInterval(0.3))
        guard case .timedOut(let group) = outcome else {
            Issue.record("expected a timeout, got \(outcome)")
            return
        }
        #expect(Date().timeIntervalSince(start) < 3)
        var alive = true
        let deadline = Date().addingTimeInterval(3)
        while alive, Date() < deadline {
            alive = kill(-group, 0) == 0
            if alive { usleep(20_000) }
        }
        #expect(!alive)
    }
}
