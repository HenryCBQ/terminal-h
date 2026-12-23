import Foundation
import Testing

@testable import SystemProbe

struct FolderSizeCacheTests {
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var measured: [String] = []
        let release = DispatchSemaphore(value: 0)
        let started = DispatchSemaphore(value: 0)
        var blocks = false

        func record(_ path: String) {
            lock.lock()
            measured.append(path)
            lock.unlock()
        }

        var paths: [String] {
            lock.lock()
            defer { lock.unlock() }
            return measured
        }
    }

    private let owner = DispatchQueue(label: "folder-size-cache-tests.owner")

    private func makeCache(_ gate: Gate, bytes: Int64 = 10, refreshInterval: TimeInterval = 0) -> FolderSizeCache {
        FolderSizeCache(
            ownerQueue: owner, workQueue: DispatchQueue(label: "folder-size-cache-tests.work"),
            refreshInterval: refreshInterval
        ) {
            path, isCancelled in
            gate.record(path)
            if gate.blocks {
                gate.started.signal()
                while !isCancelled() && gate.release.wait(timeout: .now() + 0.01) == .timedOut {}
            }
            return isCancelled() ? FolderSize(bytes: 0, isPartial: true) : FolderSize(bytes: bytes, isPartial: false)
        }
    }

    private func settle() {
        for _ in 0..<20 {
            owner.sync {}
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    @Test func measuresRequestedFoldersOnceAndRemembersThem() {
        let gate = Gate()
        let cache = makeCache(gate)
        var measured: [String] = []
        owner.sync {
            cache.onMeasured = { measured.append(contentsOf: $0) }
            cache.request("/a")
            cache.request("/a")
            cache.request("/b")
        }
        settle()
        owner.sync {
            #expect(cache.size(of: "/a") == FolderSize(bytes: 10, isPartial: false))
            #expect(cache.size(of: "/b") != nil)
            cache.request("/a")
        }
        settle()
        #expect(gate.paths == ["/a", "/b"])
        #expect(owner.sync { measured } == ["/a", "/b"])
    }

    @Test func pausingStopsTheWorkAndResumingFinishesIt() {
        let gate = Gate()
        gate.blocks = true
        let cache = makeCache(gate)
        owner.sync {
            cache.request("/a")
            cache.request("/b")
        }
        gate.started.wait()
        owner.sync { cache.setPaused(true) }
        settle()
        owner.sync {
            #expect(cache.size(of: "/a") == nil)
            #expect(cache.measuringPath == nil)
            #expect(cache.queuedCount == 2)
        }
        gate.blocks = false
        owner.sync { cache.setPaused(false) }
        settle()
        owner.sync {
            #expect(cache.size(of: "/a") == FolderSize(bytes: 10, isPartial: false))
            #expect(cache.size(of: "/b") != nil)
        }
        #expect(gate.paths == ["/a", "/a", "/b"])
    }

    @Test func invalidationDropsTheFolderAndItsAncestorsOnly() {
        let gate = Gate()
        let cache = makeCache(gate)
        owner.sync {
            ["/r", "/r/a", "/r/a/x", "/r/b", "/r/ab"].forEach(cache.request)
        }
        settle()
        let dropped = owner.sync { cache.invalidate(under: "/r/a") }
        #expect(dropped == ["/r", "/r/a"])
        owner.sync {
            #expect(cache.size(of: "/r/a/x") != nil)
            #expect(cache.size(of: "/r/b") != nil)
            #expect(cache.size(of: "/r/ab") != nil)
            #expect(cache.size(of: "/r") == nil)
            #expect(cache.displaySize(of: "/r") == FolderSize(bytes: 10, isPartial: false))
        }
    }

    @Test func aChangeWhileMeasuringKeepsTheResultAndAllowsAnotherPass() {
        let gate = Gate()
        gate.blocks = true
        let cache = makeCache(gate)
        owner.sync { cache.request("/r/a") }
        gate.started.wait()
        gate.blocks = false
        owner.sync { _ = cache.invalidate(under: "/r/a/x") }
        gate.release.signal()
        settle()
        owner.sync {
            #expect(cache.size(of: "/r/a") == nil)
            #expect(cache.displaySize(of: "/r/a") == FolderSize(bytes: 10, isPartial: false))
            cache.request("/r/a")
        }
        settle()
        owner.sync { #expect(cache.size(of: "/r/a") != nil) }
        #expect(gate.paths == ["/r/a", "/r/a"])
    }

    @Test func aFolderThatKeepsChangingIsNotMeasuredNonstop() {
        let gate = Gate()
        let cache = makeCache(gate, refreshInterval: 0.3)
        owner.sync { cache.request("/a") }
        settle()
        for _ in 0..<5 {
            owner.sync {
                cache.invalidate(under: "/a")
                cache.request("/a")
            }
        }
        #expect(gate.paths == ["/a"])
        Thread.sleep(forTimeInterval: 0.4)
        settle()
        #expect(gate.paths == ["/a", "/a"])
    }

    @Test func movingToAnotherFolderKeepsKnownSizesAndDropsPendingWork() {
        let gate = Gate()
        let cache = makeCache(gate)
        owner.sync { cache.request("/r/a") }
        settle()
        gate.blocks = true
        owner.sync {
            cache.request("/r/b")
            cache.request("/r/c")
        }
        gate.started.wait()
        owner.sync {
            cache.focus(on: "/r/a")
            #expect(cache.displaySize(of: "/r/a") == FolderSize(bytes: 10, isPartial: false))
            #expect(cache.size(of: "/r/a") == nil)
            #expect(cache.queuedCount == 0)
            #expect(cache.measuringPath == nil)
        }
        settle()
        owner.sync { #expect(cache.displaySize(of: "/r/b") == nil) }
        #expect(gate.paths == ["/r/a", "/r/b"])
    }

    @Test func anUnreadableFolderIsNotMeasuredAgainAndAgain() {
        let lock = NSLock()
        var attempts = 0
        let cache = FolderSizeCache(
            ownerQueue: owner, workQueue: DispatchQueue(label: "folder-size-cache-tests.work"), refreshInterval: 0
        ) { _, _ in
            lock.withLock { attempts += 1 }
            return nil
        }
        owner.sync {
            cache.onMeasured = { paths in paths.forEach(cache.request) }
            cache.request("/secret")
        }
        settle()
        #expect(lock.withLock { attempts } == 1)
        #expect(owner.sync { cache.displaySize(of: "/secret") } == nil)
    }

    @Test func relationCoversTheRootFolder() {
        #expect(!FolderSizeCache.isRelated("/a", to: "/"))
        #expect(FolderSizeCache.isRelated("/a", to: "/a"))
        #expect(FolderSizeCache.isRelated("/", to: "/a/b"))
        #expect(!FolderSizeCache.isRelated("/ab", to: "/a"))
    }
}
