import Foundation
import SystemProbe
import TerminalCore

@MainActor
final class GitStatusMonitor {
    private enum Timing {
        static let settle: TimeInterval = 1
        static let maximumWait: TimeInterval = 5
    }

    private static let queue = DispatchQueue(label: "terminal-h.sidebar.git", qos: .utility)

    var onChange: (() -> Void)?

    private(set) var status: GitStatusSnapshot?
    private var directory: String?
    private var isActive = false
    private var generation = 0
    private var watcher: FileSystemWatcher?
    private let refresh = Debouncer()
    private var waitingSince: Date?

    func follow(_ directory: String?) {
        pause()
        generation += 1
        self.directory = directory
        status = nil
    }

    func resume() {
        isActive = true
        scheduleRefresh(after: 0)
    }

    func pause() {
        isActive = false
        watcher?.stop()
        watcher = nil
        refresh.cancel()
        waitingSince = nil
    }

    func filesDidChange() { scheduleRefresh(after: Timing.settle) }

    private func scheduleRefresh(after delay: TimeInterval) {
        guard isActive, let directory else { return }
        let since = waitingSince ?? Date()
        waitingSince = since
        let remaining = max(0, Timing.maximumWait - Date().timeIntervalSince(since))
        refresh.schedule(after: min(delay, remaining)) { [weak self] in
            guard let self else { return }
            self.waitingSince = nil
            self.read(directory)
        }
    }

    private func read(_ directory: String) {
        let token = generation
        Self.queue.async { [weak self] in
            let reading = GitStatusProbe.read(directory)
            DispatchQueue.main.async {
                guard let self, token == self.generation, self.isActive else { return }
                switch reading {
                case .snapshot(let snapshot): self.apply(snapshot)
                case .notARepository: self.apply(nil)
                case .unavailable: break
                }
            }
        }
    }

    private func apply(_ snapshot: GitStatusSnapshot?) {
        watchGitDirectory(of: snapshot?.repository)
        guard snapshot != status else { return }
        status = snapshot
        onChange?()
    }

    private func watchGitDirectory(of repository: GitRepository?) {
        guard let repository, let directory, !repository.gitDirectory.hasPrefix(directory + "/") else {
            watcher?.stop()
            watcher = nil
            return
        }
        guard watcher == nil else { return }
        watcher = FileSystemWatcher(path: repository.gitDirectory) { [weak self] _ in
            MainActor.assumeIsolated { self?.filesDidChange() }
        }
    }
}
