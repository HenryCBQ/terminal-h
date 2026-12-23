import Foundation
import Testing

@testable import TerminalCore

struct ConcurrencyTests {
    @Test func onlyTheLastScheduledActionRuns() {
        let queue = DispatchQueue(label: "debouncer-tests")
        let debouncer = Debouncer(queue: queue)
        let ran = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var values: [Int] = []
        queue.suspend()
        for value in 1...3 {
            debouncer.schedule(after: 0) {
                values.append(value)
                ran.signal()
            }
        }
        queue.resume()
        #expect(ran.wait(timeout: .now() + 2) == .success)
        #expect(queue.sync { values } == [3])
    }

    @Test func cancellingDropsTheScheduledAction() {
        let queue = DispatchQueue(label: "debouncer-tests")
        let debouncer = Debouncer(queue: queue)
        nonisolated(unsafe) var ran = false
        debouncer.schedule(after: 0.01) { ran = true }
        debouncer.cancel()
        Thread.sleep(forTimeInterval: 0.05)
        #expect(!queue.sync { ran })
    }

    @Test func aFlagStaysCancelled() {
        let flag = CancellationFlag()
        #expect(!flag.isCancelled)
        flag.cancel()
        flag.cancel()
        #expect(flag.isCancelled)
    }
}
