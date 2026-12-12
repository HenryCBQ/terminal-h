import CoreServices
import Foundation

final class FileSystemWatcher {
    enum Change: Equatable {
        case directories(Set<String>)
        case everything
    }

    private static let latency: CFTimeInterval = 0.5
    private static let rescanFlags =
        FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
        | FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged)
        | FSEventStreamEventFlags(kFSEventStreamEventFlagUserDropped)
        | FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped)

    private var stream: FSEventStreamRef?
    private let onChange: (Change) -> Void

    init?(path: String, onChange: @escaping (Change) -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext(
            version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)
        guard
            let stream = FSEventStreamCreate(
                kCFAllocatorDefault, FileSystemWatcher.callback, &context, [path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency, flags)
        else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
    }

    deinit {
        stop()
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private static let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
        guard let info else { return }
        let watcher = Unmanaged<FileSystemWatcher>.fromOpaque(info).takeUnretainedValue()
        let list = unsafeBitCast(paths, to: NSArray.self)
        var directories = Set<String>()
        var rescan = false
        for index in 0..<count {
            if flags[index] & rescanFlags != 0 { rescan = true }
            if let path = list[index] as? String { directories.insert(normalized(path)) }
        }
        watcher.onChange(rescan ? .everything : .directories(directories))
    }

    static func normalized(_ path: String) -> String {
        FileNode.resolvedPath(of: URL(fileURLWithPath: path))
    }
}
