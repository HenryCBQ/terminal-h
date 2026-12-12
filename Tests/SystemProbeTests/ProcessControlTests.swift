import Darwin
import Foundation
import Testing
@testable import SystemProbe

struct ProcessControlTests {
    @Test func refusesLaunchdAndItself() {
        #expect(!ProcessControl.terminate(1, force: false))
        #expect(!ProcessControl.terminate(0, force: true))
        #expect(!ProcessControl.terminate(getpid(), force: true))
    }

    @Test func terminatesAChildItSpawned() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        #expect(ProcessControl.terminate(child.processIdentifier, force: false))
        child.waitUntilExit()
        #expect(child.terminationReason == .uncaughtSignal)
        #expect(child.terminationStatus == SIGTERM)
    }
}
