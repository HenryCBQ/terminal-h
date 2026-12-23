import Foundation
import TerminalCore

final class GitBranchMonitor {
    private struct Entry: Equatable {
        let gitDirectory: String?
        let branch: String?
    }

    private static let queue = DispatchQueue(label: "terminal-h.git-branch", qos: .utility)
    private static let settleDelay: TimeInterval = 0.05

    var onChange: ((_ directory: String, _ old: String?, _ new: String?) -> Void)?

    private var tracked: Set<String> = []
    private var entries: [String: Entry] = [:]
    private var watches: [String: DispatchSourceFileSystemObject] = [:]
    private var settling: Set<String> = []
    private var lookups: Set<String> = []
    private var repeatedLookups: Set<String> = []

    deinit {
        watches.values.forEach { $0.cancel() }
    }

    func branch(for directory: String?) -> String? { directory.flatMap { entries[$0]?.branch } }

    func track(_ directories: Set<String>) {
        guard directories != tracked else { return }
        let added = directories.subtracting(tracked)
        tracked = directories
        entries = entries.filter { directories.contains($0.key) }
        updateWatches()
        added.forEach(lookUp)
    }

    func refresh() { tracked.forEach(lookUp) }

    private func lookUp(_ directory: String) {
        guard lookups.insert(directory).inserted else {
            repeatedLookups.insert(directory)
            return
        }
        Self.queue.async { [weak self] in
            let gitDirectory = GitHead.gitDirectory(at: directory)
            let entry = Entry(
                gitDirectory: gitDirectory?.path, branch: gitDirectory.flatMap(GitHead.branch(inGitDirectory:)))
            DispatchQueue.main.async { self?.finishLookup(of: directory, with: entry) }
        }
    }

    private func finishLookup(of directory: String, with entry: Entry) {
        lookups.remove(directory)
        let repeats = repeatedLookups.remove(directory) != nil
        guard tracked.contains(directory) else { return }
        let previous = entries.updateValue(entry, forKey: directory)
        updateWatches()
        if previous?.branch != entry.branch { onChange?(directory, previous?.branch, entry.branch) }
        if repeats { lookUp(directory) }
    }

    private func updateWatches() {
        let wanted = Set(entries.values.compactMap(\.gitDirectory))
        for (path, watch) in watches where !wanted.contains(path) {
            watch.cancel()
            watches[path] = nil
        }
        for path in wanted where watches[path] == nil { watches[path] = makeWatch(on: path) }
    }

    private func makeWatch(on path: String) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                source.cancel()
                self.watches[path] = nil
            }
            self.gitDirectoryChanged(path)
        }
        source.resume()
        return source
    }

    private func gitDirectoryChanged(_ path: String) {
        guard settling.insert(path).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            guard let self else { return }
            self.settling.remove(path)
            for (directory, entry) in self.entries where entry.gitDirectory == path { self.lookUp(directory) }
        }
    }
}
