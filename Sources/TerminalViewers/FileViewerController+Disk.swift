import Foundation
import TerminalCore

extension FileViewerController {
    private enum Timing {
        static let diskCheckDelay: TimeInterval = 0.15
        static let reloadSpacing: TimeInterval = 0.5
    }

    func reloadFromDisk() {
        reloadFromDisk(force: true)
    }

    private func reloadFromDisk(force: Bool, knownStamp: FileStamp? = nil) {
        if isLoading || reloadInFlight {
            reloadPending = true
            reloadPendingIsForced = reloadPendingIsForced || force
            return
        }
        guard let content, !(content is MessageViewer), !(content is LoadingViewer) else {
            load()
            return
        }
        reloadInFlight = true
        let generation = diskGeneration
        let task = content.reloadTask(from: url)
        let url = url
        workQueue.async { [weak self] in
            let stamp = knownStamp ?? FileStamp.read(url)
            let result = Result { try task() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.reloadInFlight = false
                self.finishReload(result, stamp: stamp, content: content, generation: generation, force: force)
                self.drainPendingReload()
            }
        }
    }

    private func finishReload(
        _ result: Result<() -> Void, Error>, stamp: FileStamp?, content: ViewerContent, generation: Int, force: Bool
    ) {
        guard diskGeneration == generation, self.content === content else { return }
        if !force && content.hasUnsavedChanges {
            react(to: FileStamp.read(url))
            return
        }
        switch result {
        case .success(let apply):
            apply()
            loadedStamp = stamp
            acknowledgedStamp = nil
            setBanner(nil, slot: .disk)
            contentStateDidChange()
        case .failure(let error):
            setBanner(
                BannerModel(
                    style: .danger, message: "\(ViewerCopy.reloadFailed): \(error.localizedDescription)", actions: []),
                slot: .disk)
        }
    }

    func drainPendingReload() {
        guard reloadPending else { return }
        let forced = reloadPendingIsForced
        reloadPending = false
        reloadPendingIsForced = false
        DispatchQueue.main.asyncAfter(deadline: .now() + Timing.reloadSpacing) { [weak self] in
            if forced {
                self?.reloadFromDisk(force: true)
            } else {
                self?.evaluateDiskChange()
            }
        }
    }

    func fileDidChange() {
        diskCheck.schedule(after: Timing.diskCheckDelay) { [weak self] in self?.evaluateDiskChange() }
    }

    private func evaluateDiskChange() {
        let url = url
        workQueue.async { [weak self] in
            let current = FileStamp.read(url)
            DispatchQueue.main.async { self?.react(to: current) }
        }
    }

    private func react(to current: FileStamp?) {
        let reaction = DiskChangePolicy.reaction(
            loaded: loadedStamp, current: current, acknowledged: acknowledgedStamp, hasLocalEdits: hasUnsavedChanges)
        switch reaction {
        case .ignore:
            break
        case .reload:
            isMissing = false
            reloadFromDisk(force: false, knownStamp: current)
        case .warn:
            isMissing = false
            let actions = [
                BannerAction(title: ViewerCopy.reload) { [weak self] in self?.reloadFromDisk() },
                BannerAction(title: ViewerCopy.keepMine) { [weak self] in
                    guard let self else { return }
                    self.acknowledgedStamp = current
                    self.setBanner(nil, slot: .disk)
                },
            ]
            setBanner(BannerModel(style: .warning, message: ViewerCopy.diskChanged, actions: actions), slot: .disk)
        case .deleted:
            guard !isMissing else { return }
            isMissing = true
            let dismiss = BannerAction(title: ViewerCopy.dismiss) { [weak self] in self?.setBanner(nil, slot: .disk) }
            setBanner(BannerModel(style: .warning, message: ViewerCopy.diskDeleted, actions: [dismiss]), slot: .disk)
        }
    }
}
