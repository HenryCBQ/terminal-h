import AppKit
import InterfaceKit
import SystemProbe
import TerminalCore

@MainActor
final class ProcessTerminator {
    private let window: () -> NSWindow?
    private let onTerminate: () -> Void

    init(window: @escaping () -> NSWindow?, onTerminate: @escaping () -> Void) {
        self.window = window
        self.onTerminate = onTerminate
    }

    func confirm(_ entry: ProcessEntry, force: Bool) {
        confirm(
            title: force
                ? ProcessesPanelCopy.confirmForce(entry.name, entry.pid)
                : ProcessesPanelCopy.confirmTerminate(entry.name, entry.pid),
            detail: force ? ProcessesPanelCopy.forceDetail : ProcessesPanelCopy.terminateDetail,
            action: force ? ProcessesPanelCopy.forceQuit : ProcessesPanelCopy.terminate, targets: [entry], force: force)
    }

    func confirm(_ group: ProcessGroup, icon: NSImage) {
        let pids = Set(group.terminationPIDs)
        let targets = group.members.map(\.entry).filter { pids.contains($0.pid) }
        confirm(
            title: ProcessesPanelCopy.confirmTerminateApp(group.bundle.name),
            detail: ProcessesPanelCopy.appDetail(targets, total: group.members.count),
            action: ProcessesPanelCopy.terminateApp, targets: targets, force: false, icon: icon)
    }

    private func confirm(
        title: String, detail: String, action: String, targets: [ProcessEntry], force: Bool, icon: NSImage? = nil
    ) {
        let identities = targets.compactMap { ProcessControl.identity(of: $0.pid) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.icon = icon
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: ProcessesPanelCopy.cancel).keyEquivalent = "\u{1b}"
        alert.present(in: window()) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.terminate(identities, force: force) }
        }
    }

    private func terminate(_ identities: [ProcessIdentity], force: Bool) {
        guard !identities.map({ ProcessControl.terminate($0, force: force) }).contains(true) else {
            onTerminate()
            return
        }
        let alert = NSAlert()
        alert.messageText = ProcessesPanelCopy.failure
        alert.informativeText = ProcessesPanelCopy.failureDetail
        alert.present(in: window())
    }
}
