import Foundation
import Testing
@testable import TerminalCore

struct CommandOutcomeTests {
    @Test func outcomeFollowsTheExitCode() {
        #expect(CommandOutcome(finished: false, exitCode: nil) == .running)
        #expect(CommandOutcome(finished: true, exitCode: 0) == .succeeded)
        #expect(CommandOutcome(finished: true, exitCode: 2) == .failed(2))
        #expect(CommandOutcome(finished: true, exitCode: 130) == .interrupted)
        #expect(CommandOutcome(finished: true, exitCode: nil) == .unknown)
    }

    @Test func durationIsWrittenTheSpanishWay() {
        #expect(CommandDuration.text(0.32) == "320 ms")
        #expect(CommandDuration.text(2.34) == "2,3 s")
        #expect(CommandDuration.text(59.97) == "1 min 00 s")
        #expect(CommandDuration.text(125) == "2 min 05 s")
        #expect(CommandDuration.text(3725) == "1 h 02 min")
    }

    @Test func badgeHidesQuickSuccessesButAlwaysShowsFailures() {
        #expect(CommandDuration.badge(seconds: 0.1, outcome: .succeeded) == nil)
        #expect(CommandDuration.badge(seconds: 1.5, outcome: .succeeded) == "1,5 s")
        #expect(CommandDuration.badge(seconds: 0.1, outcome: .failed(1)) == "✗ 1 · 100 ms")
        #expect(CommandDuration.badge(seconds: nil, outcome: .interrupted) == "interrumpido")
    }

    @Test func arrowShortcutsShowArrows() {
        #expect(AppCommand.previousBlock.shortcut?.symbol == "⌘↑")
        #expect(AppCommand.copyBlockCommand.shortcut?.symbol == "⇧⌘C")
    }

    @Test func durationsJustUnderASecondRollOverToSeconds() {
        #expect(CommandDuration.text(0.9996) == "1,0 s")
        #expect(CommandDuration.text(0.9994) == "999 ms")
    }
}
