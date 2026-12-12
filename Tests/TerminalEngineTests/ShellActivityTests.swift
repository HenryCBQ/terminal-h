import Foundation
import Testing

@testable import TerminalEngine

struct ShellActivityTests {
    private func block(_ id: Int, _ command: String, finished: Bool, exit: Int32? = 0) -> VTBlock {
        let start = Date(timeIntervalSince1970: 100)
        return VTBlock(
            id: id, command: command, promptRow: 0, outputRow: 1, started: start,
            finished: finished ? start.addingTimeInterval(2) : nil, exitCode: finished ? exit : nil)
    }

    @Test func aRunningCommandIsReportedUntilItFinishes() {
        let activity = VTSurfaceView.activity(
            blocks: [block(1, "ls", finished: true), block(2, "make", finished: false)], atPrompt: false)
        #expect(activity.runningCommand == "make")
        #expect(activity.lastCommand == "ls")
        #expect(activity.lastOutcome == .succeeded)
        #expect(activity.lastDuration == 2)
    }

    @Test func atThePromptNothingIsRunning() {
        let activity = VTSurfaceView.activity(blocks: [block(1, "false", finished: true, exit: 1)], atPrompt: true)
        #expect(activity.isAtPrompt)
        #expect(activity.runningCommand == nil)
        #expect(activity.lastOutcome == .failed(1))
        #expect(activity.lastCommandID == 1)
    }
}
