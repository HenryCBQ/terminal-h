import AppKit
import InterfaceKit
import TerminalCore

final class WorkspaceTab {
    let container = PaneContainer()
    weak var activePane: (any WorkspacePane)?

    var panes: [any WorkspacePane] { container.panes }

    var currentPane: (any WorkspacePane)? { activePane ?? container.panes.first }

    var firstTerminal: TerminalPane? { panes.lazy.compactMap { $0 as? TerminalPane }.first }

    var item: TabItem {
        let pane = currentPane
        let label = TabLabel.make(
            workingDirectory: pane?.workingDirectory, runningCommand: pane?.activity.runningCommand,
            processName: pane?.runningProcessName, home: NSHomeDirectory())
        guard let pane, !(pane is TerminalPane) else {
            return TabItem(id: ObjectIdentifier(self), label: label, status: status)
        }
        let document = TabLabel(title: pane.title, symbol: "doc.text", detail: pane.workingDirectory ?? "")
        let isPreview = (pane as? FileViewerPane)?.isPreview ?? false
        return TabItem(id: ObjectIdentifier(self), label: document, status: status, isPreview: isPreview)
    }

    var status: TabStatus {
        let panes = container.panes
        if panes.contains(where: { $0.runningProcessName != nil || $0.activity.runningCommand != nil }) {
            return .running
        }
        if panes.contains(where: {
            if case .failed = $0.activity.lastOutcome { return true }
            return false
        }) {
            return .failed
        }
        return .idle
    }
}
