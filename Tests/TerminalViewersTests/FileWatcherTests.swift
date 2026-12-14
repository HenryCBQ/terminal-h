import Foundation
import Testing

@testable import TerminalViewers

struct FileWatcherTests {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func increment() {
            lock.lock()
            value += 1
            lock.unlock()
        }

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @Test func fileRecreatedLongAfterDeletionIsWatchedAgain() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("vigilado.txt", text: "uno")
        let queue = DispatchQueue(label: "terminal-h.tests.watcher")
        let counter = Counter()
        let watcher = queue.sync { FileWatcher(url: file, queue: queue) { counter.increment() } }
        defer { queue.sync { watcher.cancel() } }
        try FileManager.default.removeItem(at: file)
        try await waitUntil { counter.count > 0 && queue.sync { !watcher.isWatchingFile } }
        try await Task.sleep(nanoseconds: 600_000_000)
        #expect(queue.sync { !watcher.isWatchingFile })
        let before = counter.count
        try Data("dos".utf8).write(to: file)
        try await waitUntil { queue.sync { watcher.isWatchingFile } && counter.count > before }
        #expect(queue.sync { watcher.isWatchingFile })
        let rearmed = counter.count
        try Data("tres".utf8).write(to: file)
        try await waitUntil { counter.count > rearmed }
        #expect(counter.count > rearmed)
    }

    @Test func missingFileAtStartIsPickedUpWhenCreated() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = directory.url.appendingPathComponent("tarde.txt")
        let queue = DispatchQueue(label: "terminal-h.tests.watcher")
        let counter = Counter()
        let watcher = queue.sync { FileWatcher(url: file, queue: queue) { counter.increment() } }
        defer { queue.sync { watcher.cancel() } }
        try Data("hola".utf8).write(to: file)
        try await waitUntil { queue.sync { watcher.isWatchingFile } }
        #expect(queue.sync { watcher.isWatchingFile })
        #expect(counter.count > 0)
    }
}
