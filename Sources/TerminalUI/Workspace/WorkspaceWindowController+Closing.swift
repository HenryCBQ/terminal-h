import AppKit
import TerminalCore

extension WorkspaceWindowController {
    public func closeCurrentTab() { closeTab(at: tabs.selectedIndex) }

    public func closeActivePane() {
        guard let pane = activePane else {
            window?.close()
            return
        }
        confirmClose(of: [pane], scope: .pane) { [weak self, weak pane] in
            guard let self, let pane, pane.superview != nil else { return }
            pane.terminate()
            self.remove(pane)
        }
    }

    func closeTab(at index: Int) {
        guard let tab = tabs.tab(at: index) else { return }
        closeAll([tab], scope: tabs.count == 1 ? .window : .tab)
    }

    func closeTabs(_ closing: [WorkspaceTab]) {
        if !closing.isEmpty { closeAll(closing, scope: .tabs(closing.count)) }
    }

    func remove(_ pane: any WorkspacePane) {
        guard let tab = tabs.tab(containing: pane) else { return }
        let index = tab.panes.firstIndex { $0 === pane } ?? 0
        let wasActive = tab.activePane === pane
        lastCommandSeen[ObjectIdentifier(pane)] = nil
        if tab.container.remove(pane) {
            discard(tab)
            return
        }
        if wasActive {
            let remaining = tab.panes
            let next = remaining[min(index, remaining.count - 1)]
            tab.activePane = next
            if tab === tabs.current { next.focus() }
        }
        refreshChrome()
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !closeConfirmed, !(runningProcesses.isEmpty && unsavedDocuments.isEmpty) else { return true }
        confirmClose(of: tabs.panes, scope: .window) { [weak self, weak sender] in
            self?.closeConfirmed = true
            sender?.close()
        }
        return false
    }

    private func closeAll(_ closing: [WorkspaceTab], scope: CloseScope) {
        confirmClose(of: closing.flatMap(\.panes), scope: scope) { [weak self] in
            for tab in closing {
                guard let self, self.tabs.index(of: tab) != nil else { continue }
                tab.panes.forEach { $0.terminate() }
                self.discard(tab)
            }
        }
    }

    private func discard(_ tab: WorkspaceTab) {
        let (removed, wasSelected) = tabs.remove(tab)
        guard removed else { return }
        tab.panes.forEach { lastCommandSeen[ObjectIdentifier($0)] = nil }
        tab.container.removeFromSuperview()
        if tabs.isEmpty {
            closeConfirmed = true
            window?.close()
        } else if wasSelected {
            showCurrentTab()
        } else {
            refreshChrome()
        }
    }

    private func confirmClose(of panes: [any WorkspacePane], scope: CloseScope, then action: @escaping () -> Void) {
        let unsaved = panes.compactMap(\.unsavedDocumentName)
        let running = panes.compactMap(\.runningProcessName)
        let window = self.window
        let proceed = { CloseConfirmation.confirm(scope, runningProcesses: running, in: window, then: action) }
        guard !unsaved.isEmpty else {
            proceed()
            return
        }
        CloseConfirmation.confirmDiscard(documents: unsaved, in: window, then: proceed)
    }
}
