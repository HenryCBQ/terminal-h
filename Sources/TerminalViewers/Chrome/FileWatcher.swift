import Foundation

final class FileWatcher {
    static let rearmDelay: TimeInterval = 0.25
    static let maximumRetryDelay: TimeInterval = 2

    private let url: URL
    private let queue: DispatchQueue
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var directorySource: DispatchSourceFileSystemObject?
    private var isCancelled = false

    init(url: URL, queue: DispatchQueue = .main, onChange: @escaping () -> Void) {
        self.url = url
        self.queue = queue
        self.onChange = onChange
        arm(retryDelay: Self.rearmDelay)
    }

    deinit {
        source?.cancel()
        directorySource?.cancel()
    }

    var isWatchingFile: Bool { source != nil }

    func cancel() {
        isCancelled = true
        source?.cancel()
        source = nil
        directorySource?.cancel()
        directorySource = nil
    }

    private func arm(retryDelay: TimeInterval) {
        guard !isCancelled, source == nil else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else {
            waitForFile(retryDelay: retryDelay)
            return
        }
        directorySource?.cancel()
        directorySource = nil
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .rename, .delete, .attrib], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let source = self.source else { return }
            let events = source.data
            self.onChange()
            if events.contains(.rename) || events.contains(.delete) {
                source.cancel()
                self.source = nil
                self.queue.asyncAfter(deadline: .now() + Self.rearmDelay) { [weak self] in
                    guard let self else { return }
                    self.arm(retryDelay: Self.rearmDelay)
                    if self.source != nil { self.onChange() }
                }
            }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        self.source = source
        source.resume()
    }

    private func waitForFile(retryDelay: TimeInterval) {
        guard !isCancelled else { return }
        if directorySource == nil {
            watchDirectory()
        }
        guard directorySource == nil else { return }
        queue.asyncAfter(deadline: .now() + retryDelay) { [weak self] in
            self?.arm(retryDelay: min(retryDelay * 2, Self.maximumRetryDelay))
        }
    }

    private func watchDirectory() {
        let directory = url.deletingLastPathComponent()
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .link], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let directorySource = self.directorySource else { return }
            let events = directorySource.data
            if events.contains(.rename) || events.contains(.delete) {
                directorySource.cancel()
                self.directorySource = nil
                self.waitForFile(retryDelay: Self.rearmDelay)
                return
            }
            self.arm(retryDelay: Self.rearmDelay)
            if self.source != nil { self.onChange() }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        directorySource = source
        source.resume()
    }
}
