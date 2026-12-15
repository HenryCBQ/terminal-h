import Foundation

public final class FolderSizeCache {
    public typealias Measure = (_ path: String, _ isCancelled: @escaping () -> Bool) -> FolderSize?

    private final class Job: @unchecked Sendable {
        let path: String
        let generation: Int
        private let lock = NSLock()
        private var cancelled = false

        init(path: String, generation: Int) {
            self.path = path
            self.generation = generation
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

    public static let measureOnDisk: Measure = { path, isCancelled in
        FolderSizing.measure(URL(fileURLWithPath: path), isCancelled: isCancelled)
    }

    private let ownerQueue: DispatchQueue
    private let workQueue: DispatchQueue
    private let measure: Measure
    private var sizes: [String: FolderSize] = [:]
    private var staleSizes: [String: FolderSize] = [:]
    private var queued: [String] = []
    private var queuedPaths: Set<String> = []
    private var running: [Job] = []
    private let concurrency: Int
    private var generation = 0
    public private(set) var isPaused = false
    public var onMeasured: ((String) -> Void)?

    public init(
        ownerQueue: DispatchQueue = .main,
        workQueue: DispatchQueue = DispatchQueue(label: "terminal-h.folder-size", qos: .utility),
        concurrency: Int = 1,
        measure: @escaping Measure = FolderSizeCache.measureOnDisk
    ) {
        self.ownerQueue = ownerQueue
        self.workQueue = workQueue
        self.concurrency = max(1, concurrency)
        self.measure = measure
    }

    public var measuringPath: String? { running.first?.path }
    public var queuedCount: Int { queued.count }

    public func size(of path: String) -> FolderSize? { sizes[path] }

    public func displaySize(of path: String) -> FolderSize? { sizes[path] ?? staleSizes[path] }

    public func request(_ path: String) {
        guard sizes[path] == nil, !running.contains(where: { $0.path == path }), queuedPaths.insert(path).inserted
        else { return }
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
        let dropped = Set(sizes.keys.filter { Self.isRelated($0, to: path) })
        for key in dropped {
            staleSizes[key] = sizes.removeValue(forKey: key)
        }
        for job in running where Self.isRelated(job.path, to: path) || Self.isAncestor(path, of: job.path) {
            job.cancel()
        }
        return dropped
    }

    public func reset() {
        generation += 1
        running.forEach { $0.cancel() }
        running.removeAll()
        sizes.removeAll()
        staleSizes.removeAll()
        queued.removeAll()
        queuedPaths.removeAll()
    }

    static func isRelated(_ key: String, to path: String) -> Bool {
        key == path || isAncestor(key, of: path)
    }

    private static func isAncestor(_ ancestor: String, of path: String) -> Bool {
        if ancestor == "/" { return path != "/" }
        return path.hasPrefix(ancestor + "/")
    }

    private func runNext() {
        while !isPaused, running.count < concurrency, !queued.isEmpty {
            let path = queued.removeFirst()
            queuedPaths.remove(path)
            let job = Job(path: path, generation: generation)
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
        guard job.generation == generation else { return }
        running.removeAll { $0 === job }
        if job.isCancelled {
            if sizes[job.path] == nil, queuedPaths.insert(job.path).inserted { queued.insert(job.path, at: 0) }
        } else {
            staleSizes.removeValue(forKey: job.path)
            if let size {
                sizes[job.path] = FolderSize(bytes: size.bytes, isPartial: size.isPartial)
                for (path, bytes) in size.subfolders where sizes[path] == nil {
                    sizes[path] = FolderSize(bytes: bytes, isPartial: false)
                    staleSizes.removeValue(forKey: path)
                    if queuedPaths.remove(path) != nil { queued.removeAll { $0 == path } }
                    onMeasured?(path)
                }
            }
            onMeasured?(job.path)
        }
        runNext()
    }
}
