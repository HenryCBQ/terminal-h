import Foundation
import SystemProbe
import TerminalCore

final class FileSearchSession {
    private static let rebuildDelay: TimeInterval = 1.5
    private static let indexQueue = DispatchQueue(label: "terminal-h.sidebar.file-index", qos: .userInitiated)
    private static let searchQueue = DispatchQueue(label: "terminal-h.sidebar.file-search", qos: .userInitiated)

    struct Scope {
        let root: String
        let showsHidden: Bool
    }

    var onResults: (([IndexedFile]) -> Void)?

    private(set) var query = ""
    private var scope: Scope?
    private var model: FileSearchModel?
    private var indexing: CancellationFlag?
    private var searching: CancellationFlag?
    private var isStale = false
    private var rebuildScheduled = false

    deinit {
        indexing?.cancel()
        searching?.cancel()
    }

    var isSearching: Bool { !query.isEmpty }

    var isWaitingForIndex: Bool { indexing != nil && model == nil }

    var isPartial: Bool { model?.isComplete == false }

    func reset(to scope: Scope?) {
        self.scope = scope
        indexing?.cancel()
        indexing = nil
        searching?.cancel()
        model = nil
        isStale = false
    }

    func search(_ text: String) {
        query = text
        searching?.cancel()
        guard isSearching else { return }
        if let model {
            run(in: model)
            if isStale { scheduleRebuild() }
        } else {
            buildIndex()
        }
    }

    func filesDidChange(_ change: FileSystemWatcher.Change, under root: String) {
        guard model != nil || indexing != nil else { return }
        if case .directories(let paths) = change, paths.allSatisfy({ FileSearchIndex.isSkipped($0, under: root) }) {
            return
        }
        isStale = true
        scheduleRebuild()
    }

    private func scheduleRebuild() {
        guard isSearching, !rebuildScheduled else { return }
        rebuildScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rebuildDelay) { [weak self] in
            guard let self else { return }
            self.rebuildScheduled = false
            guard self.isStale, self.isSearching else { return }
            if self.indexing != nil { self.scheduleRebuild() } else { self.buildIndex() }
        }
    }

    private func buildIndex() {
        guard indexing == nil, let scope else { return }
        let ticket = CancellationFlag()
        indexing = ticket
        isStale = false
        Self.indexQueue.async { [weak self] in
            let snapshot = FileSearchIndex.scan(
                URL(fileURLWithPath: scope.root, isDirectory: true), showsHidden: scope.showsHidden,
                isCancelled: { ticket.isCancelled })
            guard !ticket.isCancelled else { return }
            let model = FileSearchModel(snapshot)
            DispatchQueue.main.async {
                guard let self, !ticket.isCancelled else { return }
                self.finishIndexing(model)
            }
        }
    }

    private func finishIndexing(_ model: FileSearchModel) {
        indexing = nil
        self.model = model
        if isSearching { run(in: model) }
        if isStale { scheduleRebuild() }
    }

    private func run(in model: FileSearchModel) {
        searching?.cancel()
        let ticket = CancellationFlag()
        searching = ticket
        let query = query
        Self.searchQueue.async { [weak self] in
            let files = model.results(for: query, isCancelled: { ticket.isCancelled })
            DispatchQueue.main.async {
                guard let self, !ticket.isCancelled else { return }
                self.onResults?(files)
            }
        }
    }
}
