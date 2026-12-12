import Foundation

final class FileWatcher {
    private static let rearmDelay: TimeInterval = 0.25
    private static let maximumRearmAttempts = 20

    private let url: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var isCancelled = false

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        arm(attempt: 0)
    }

    deinit {
        source?.cancel()
    }

    func cancel() {
        isCancelled = true
        source?.cancel()
        source = nil
    }

    private func arm(attempt: Int) {
        guard !isCancelled else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else {
            guard attempt < Self.maximumRearmAttempts else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.rearmDelay) { [weak self] in
                self?.arm(attempt: attempt + 1)
            }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .rename, .delete, .attrib], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, let source = self.source else { return }
            let events = source.data
            self.onChange()
            if events.contains(.rename) || events.contains(.delete) {
                source.cancel()
                self.source = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.rearmDelay) { [weak self] in
                    self?.arm(attempt: 0)
                    self?.onChange()
                }
            }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        self.source = source
        source.resume()
    }
}
