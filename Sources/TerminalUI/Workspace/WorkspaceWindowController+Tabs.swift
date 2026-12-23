import AppKit

extension WorkspaceWindowController {
    public func newTab() { addTab(workingDirectory: NSHomeDirectory()) }

    public func selectTab(at index: Int) {
        if tabs.tab(at: index) != nil { showTab(index) }
    }

    public func selectLastTab() { selectTab(at: tabs.count - 1) }

    public func cycleTab(forward: Bool) {
        if tabs.count > 1 { showTab(tabs.index(cycling: forward)) }
    }

    public func duplicateCurrentTab() { duplicateTab(at: tabs.selectedIndex) }

    func addTab(workingDirectory: String?) {
        insertTab(with: makeTerminalPane(workingDirectory: workingDirectory))
    }

    func insertTab(with pane: any WorkspacePane) {
        let tab = WorkspaceTab()
        tab.container.setRoot(pane)
        tab.activePane = pane
        tabs.insertAfterSelected(tab)
        showCurrentTab()
    }

    func showTab(_ index: Int) {
        tabs.select(index)
        showCurrentTab()
    }

    func showCurrentTab() {
        guard let tab = tabs.current else { return }
        if tab.container.superview !== tabHost {
            tabHost.subviews.forEach { $0.removeFromSuperview() }
            tab.container.frame = tabHost.bounds
            tab.container.autoresizingMask = [.width, .height]
            tabHost.addSubview(tab.container)
        }
        refreshChrome()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.tabs.current === tab else { return }
            tab.currentPane?.focus()
        }
    }

    func moveTab(from: Int, to: Int) {
        tabs.move(from: from, to: to)
        refreshChrome()
    }

    func perform(_ action: TabAction, onTabAt index: Int) {
        guard let tab = tabs.tab(at: index) else { return }
        switch action {
        case .duplicate: duplicateTab(at: index)
        case .keepOpen:
            for case let viewer as FileViewerPane in tab.panes { viewer.keepOpen() }
            refreshChrome()
        case .close: closeTab(at: index)
        case .closeOthers: closeTabs(tabs.tabs.filter { $0 !== tab })
        case .closeToTheRight: closeTabs(Array(tabs.tabs[(index + 1)...]))
        }
    }

    private func duplicateTab(at index: Int) {
        guard let source = tabs.tab(at: index) else { return }
        let copy = WorkspaceTab()
        copy.container.copyLayout(of: source.container) { [unowned self] pane in
            let duplicate = self.duplicate(pane)
            if pane === source.currentPane { copy.activePane = duplicate }
            return duplicate
        }
        tabs.insert(copy, at: index + 1)
        showCurrentTab()
    }

    private func duplicate(_ pane: any WorkspacePane) -> any WorkspacePane {
        guard let viewer = pane as? FileViewerPane else {
            return makeTerminalPane(workingDirectory: pane.workingDirectory)
        }
        return makeViewerPane(url: viewer.url, line: nil, isPreview: false)
    }
}
