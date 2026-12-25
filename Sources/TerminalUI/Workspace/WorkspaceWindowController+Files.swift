import AppKit
import TerminalViewers

public typealias DocumentZoom = ViewerZoomStep

extension WorkspaceWindowController {
    public func zoomActiveDocument(_ step: DocumentZoom) -> Bool {
        (activePane as? FileViewerPane)?.zoom(step) ?? false
    }

    public func saveActiveDocument() { (activePane as? FileViewerPane)?.save() }

    public func openFile(_ url: URL, line: Int? = nil, inNewTab: Bool = false) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return
        }
        if isDirectory.boolValue {
            addTab(workingDirectory: url.path)
            return
        }
        if let (tab, open) = openViewer(of: url) {
            tab.activePane = open
            tabs.index(of: tab).map(showTab)
            if inNewTab { open.keepOpen() }
            open.reveal(line: line)
            open.focus()
            return
        }
        if FileRoute.send(url, using: services.externalFiles) { return }
        let viewer = makeViewerPane(url: url, line: line, isPreview: !inNewTab)
        guard !inNewTab, let (tab, replaceable) = replaceableViewer() else {
            insertTab(with: viewer)
            return
        }
        tab.container.replace(replaceable, with: viewer)
        replaceable.terminate()
        DispatchQueue.main.async { withExtendedLifetime(replaceable) {} }
        tab.activePane = viewer
        tabs.index(of: tab).map(showTab)
    }

    private func openViewer(of url: URL) -> (tab: WorkspaceTab, viewer: FileViewerPane)? {
        let resolved = url.resolvingSymlinksInPath()
        return firstViewer(in: tabs.tabs) { $0.url == url || $0.url.resolvingSymlinksInPath() == resolved }
    }

    private func replaceableViewer() -> (tab: WorkspaceTab, viewer: FileViewerPane)? {
        firstViewer(in: [tabs.current].compactMap { $0 } + tabs.tabs, where: \.isReplaceable)
    }

    private func firstViewer(
        in tabs: [WorkspaceTab], where matches: (FileViewerPane) -> Bool
    ) -> (tab: WorkspaceTab, viewer: FileViewerPane)? {
        for tab in tabs {
            for case let viewer as FileViewerPane in tab.panes where matches(viewer) { return (tab, viewer) }
        }
        return nil
    }

    func makeViewerPane(url: URL, line: Int?, isPreview: Bool) -> FileViewerPane {
        let viewer = FileViewerPane(url: url, line: line, font: services.editorFont, isPreview: isPreview)
        viewer.paneDelegate = self
        return viewer
    }

    func pane(_ pane: any WorkspacePane, openFile url: URL, line: Int?, inNewTab: Bool) {
        openFile(url, line: line, inNewTab: inNewTab)
    }

    func pane(_ pane: any WorkspacePane, openFile url: URL, anchor: String?, inNewTab: Bool) {
        openFile(url, inNewTab: inNewTab)
        guard let anchor, let viewer = activePane as? FileViewerPane,
            viewer.url.resolvingSymlinksInPath() == url.resolvingSymlinksInPath()
        else { return }
        viewer.reveal(anchor: anchor)
    }
}
