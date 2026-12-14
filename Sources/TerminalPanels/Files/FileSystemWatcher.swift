import CoreServices
import Foundation
import SystemProbe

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
        | FSEventStreamEventFlags(kFSEventStreamEventFlagEventIdsWrapped)
    private static let historyDoneFlag = FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone)

    private var stream: FSEventStreamRef?
    private let onChange: (Change) -> Void
    private(set) var lastEventID: FSEventStreamEventId

    convenience init?(path: String, since eventID: FSEventStreamEventId? = nil, onChange: @escaping (Change) -> Void) {
        self.init(paths: [path], since: eventID, onChange: onChange)
    }

    init?(paths: [String], since eventID: FSEventStreamEventId? = nil, onChange: @escaping (Change) -> Void) {
        self.onChange = onChange
        lastEventID = eventID ?? FSEventsGetCurrentEventId()
        var context = FSEventStreamContext(
            version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)
        guard
            let stream = FSEventStreamCreate(
                kCFAllocatorDefault, FileSystemWatcher.callback, &context, paths as CFArray,
                eventID ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency, flags)
        else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        guard FSEventStreamStart(stream) else {
            stop()
            return nil
        }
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

    private static let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
        guard let info else { return }
        let watcher = Unmanaged<FileSystemWatcher>.fromOpaque(info).takeUnretainedValue()
        let list = unsafeBitCast(paths, to: NSArray.self)
        var directories = Set<String>()
        var rescan = false
        for index in 0..<count {
            watcher.lastEventID = max(watcher.lastEventID, ids[index])
            if flags[index] & historyDoneFlag != 0 { continue }
            if flags[index] & rescanFlags != 0 { rescan = true }
            if let path = list[index] as? String { directories.insert(normalized(path)) }
        }
        guard rescan || !directories.isEmpty else { return }
        watcher.onChange(rescan ? .everything : .directories(directories))
    }

    static func normalized(_ path: String) -> String {
        FileListing.resolvedPath(of: URL(fileURLWithPath: path))
    }
}
