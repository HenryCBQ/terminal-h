import Foundation

public final class FolderSizeCache {
    public typealias Measure = (_ path: String, _ isCancelled: @escaping () -> Bool) -> FolderSize?

    private final class Job: @unchecked Sendable {
        let path: String
        let startedAt = Date()
        var changedMeanwhile = false
        private let lock = NSLock()
        private var cancelled = false

        init(path: String) {
            self.path = path
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }
    }

    private struct Entry {
        var size: FolderSize?
        var isFresh: Bool
        var refreshableAt: Date
    }

    public static let measureOnDisk: Measure = { path, isCancelled in
        FolderSizing.measure(URL(fileURLWithPath: path), isCancelled: isCancelled)
    }

    public static let defaultRefreshInterval: TimeInterval = 3
    private static let maximumRefreshInterval: TimeInterval = 120
    private static let restPerSecondMeasured: Double = 20
    private static let entryLimit = 20_000

    private let ownerQueue: DispatchQueue
    private let workQueue: DispatchQueue
    private let measure: Measure
    private let concurrency: Int
    private let refreshInterval: TimeInterval
    private var entries: [String: Entry] = [:]
    private var queued: [String] = []
    private var queuedPaths: Set<String> = []
    private var postponed: Set<String> = []
    private var running: [Job] = []
    public private(set) var isPaused = false
    public var onMeasured: ((Set<String>) -> Void)?

    public init(
        ownerQueue: DispatchQueue = .main,
        workQueue: DispatchQueue = DispatchQueue(label: "terminal-h.folder-size", qos: .userInitiated),
        concurrency: Int = 1,
        refreshInterval: TimeInterval = FolderSizeCache.defaultRefreshInterval,
        measure: @escaping Measure = FolderSizeCache.measureOnDisk
    ) {
        self.ownerQueue = ownerQueue
        self.workQueue = workQueue
        self.concurrency = max(1, concurrency)
        self.refreshInterval = refreshInterval
        self.measure = measure
    }

    public var measuringPath: String? { running.first?.path }
    public var queuedCount: Int { queued.count }

    public func size(of path: String) -> FolderSize? {
        entries[path].flatMap { $0.isFresh ? $0.size : nil }
    }

    public func displaySize(of path: String) -> FolderSize? { entries[path]?.size }

    public func isAwaited(_ path: String) -> Bool {
        queuedPaths.contains(path) || running.contains { $0.path == path }
    }

    public func request(_ path: String) {
        let entry = entries[path]
        guard entry?.isFresh != true, !queuedPaths.contains(path), !running.contains(where: { $0.path == path })
        else { return }
        if let delay = entry?.refreshableAt.timeIntervalSinceNow, delay > 0 {
            postpone(path, by: delay)
            return
        }
        queuedPaths.insert(path)
        queued.append(path)
        runNext()
    }

    public func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            running.forEach { $0.cancel() }
        } else {
            runNext()
        }
    }

    @discardableResult
    public func invalidate(under path: String) -> Set<String> {
        let stale = Set(entries.filter { $0.value.isFresh && Self.isRelated($0.key, to: path) }.keys)
        for key in stale { entries[key]?.isFresh = false }
        for job in running where Self.isRelated(job.path, to: path) || Self.isAncestor(path, of: job.path) {
            job.changedMeanwhile = true
        }
        return stale
    }

    public func invalidateAll() {
        for key in entries.keys { entries[key]?.isFresh = false }
        running.forEach { $0.changedMeanwhile = true }
    }

    public func focus(on root: String?) {
        invalidateAll()
        if entries.count > Self.entryLimit { entries.removeAll() }
        queued.removeAll()
        queuedPaths.removeAll()
        postponed.removeAll()
        running.removeAll { job in
            if let root, Self.isRelated(root, to: job.path) { return false }
            job.cancel()
            return true
        }
        runNext()
    }

    static func isRelated(_ key: String, to path: String) -> Bool {
        key == path || isAncestor(key, of: path)
    }

    private static func isAncestor(_ ancestor: String, of path: String) -> Bool {
        if ancestor == "/" { return path != "/" }
        return path.hasPrefix(ancestor + "/")
    }

    private func postpone(_ path: String, by delay: TimeInterval) {
        guard postponed.insert(path).inserted else { return }
        ownerQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.postponed.remove(path) != nil else { return }
            self.request(path)
        }
    }

    private func runNext() {
        while !isPaused, running.count < concurrency, !queued.isEmpty {
            let path = queued.removeFirst()
            queuedPaths.remove(path)
            let job = Job(path: path)
            running.append(job)
            let measure = measure
            let ownerQueue = ownerQueue
            workQueue.async { [weak self] in
                let size = measure(path) { job.isCancelled }
                ownerQueue.async { self?.finish(job, size: size) }
            }
        }
    }

    private func finish(_ job: Job, size: FolderSize?) {
        guard let position = running.firstIndex(where: { $0 === job }) else { return }
        running.remove(at: position)
        defer { runNext() }
        if job.isCancelled {
            if queuedPaths.insert(job.path).inserted { queued.insert(job.path, at: 0) }
            return
        }
        store(size, from: job)
    }

    private func store(_ size: FolderSize?, from job: Job) {
        let now = Date()
        let rest = min(now.timeIntervalSince(job.startedAt) * Self.restPerSecondMeasured, Self.maximumRefreshInterval)
        let isFresh = !job.changedMeanwhile
        entries[job.path] = Entry(
            size: size.map { FolderSize(bytes: $0.bytes, isPartial: $0.isPartial) }, isFresh: isFresh,
            refreshableAt: now.addingTimeInterval(refreshInterval == 0 ? 0 : max(refreshInterval, rest)))
        var measured: Set<String> = [job.path]
        for (path, bytes) in size?.subfolders ?? [:] where entries[path]?.isFresh != true {
            entries[path] = Entry(
                size: FolderSize(bytes: bytes, isPartial: false), isFresh: isFresh,
                refreshableAt: now.addingTimeInterval(refreshInterval))
            postponed.remove(path)
            measured.insert(path)
        }
        queued.removeAll { measured.contains($0) }
        queuedPaths.subtract(measured)
        onMeasured?(measured)
    }
}
