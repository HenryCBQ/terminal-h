import AppKit
import InterfaceKit
import TerminalCore

extension FilesPanelController {
    var selectedNode: FileNode? { node(atRow: outline.selectedRow) }

    func node(atRow row: Int) -> FileNode? {
        row >= 0 ? outline.item(atRow: row) as? FileNode : nil
    }

    func open(_ node: FileNode) {
        if node.isExpandable {
            if !actions.changeDirectory(node.url.path) { setRoot(node.url.path) }
        } else if node.entry.isPackage {
            NSWorkspace.shared.open(node.url)
        } else {
            actions.openFile(node.url, false)
        }
    }

    func openInNewTab(_ node: FileNode) {
        guard node.isDocument else { return open(node) }
        actions.openFile(node.url, true)
    }

    func changeTerminalDirectory(to node: FileNode) {
        if !actions.changeDirectory(node.containingDirectory.path) { NSSound.beep() }
    }

    @objc func doubleClicked() {
        if let node = node(atRow: outline.clickedRow) { open(node) }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let node = selectedNode
        switch (event.keyCode, event.shortcutModifiers) {
        case (KeyCode.returnKey, []), (KeyCode.enter, []):
            guard let node else { return false }
            open(node)
        case (KeyCode.returnKey, .command), (KeyCode.enter, .command):
            guard let node else { return false }
            openInNewTab(node)
        case (KeyCode.space, []):
            guard let node else { return false }
            if node.isExpandable, searchResults == nil {
                if outline.isItemExpanded(node) { outline.collapseItem(node) } else { outline.expandItem(node) }
            } else {
                togglePreview()
            }
        case (KeyCode.escape, []):
            guard search.isSearching else { return false }
            search(for: "")
        case (KeyCode.delete, .command):
            guard let node, node.searchHint == nil else { return false }
            operations.moveToTrash(node.url)
        default:
            return false
        }
        return true
    }
}

extension FilesPanelController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let node = node(atRow: outline.clickedRow)
        if let node {
            addOpeningItems(for: node, to: menu)
            menu.addItem(.separator())
        }
        if let directory = node?.containingDirectory ?? rootPath.map({ URL(fileURLWithPath: $0, isDirectory: true) }) {
            addEditingItems(for: node, in: directory, to: menu)
            menu.addItem(.separator())
        }
        menu.add(FilesPanelCopy.showHidden) { [weak self] in self?.toggleHidden() }.state = showsHidden ? .on : .off
    }

    private func addOpeningItems(for node: FileNode, to menu: NSMenu) {
        menu.add(FilesPanelCopy.open) { [weak self] in self?.open(node) }
        if node.isDocument {
            menu.add(FilesPanelCopy.openInNewTab) { [weak self] in self?.openInNewTab(node) }
        }
        menu.add(FilesPanelCopy.quickLook) { [weak self] in self?.showPreview(of: node) }
        menu.add(FilesPanelCopy.openDefault) { NSWorkspace.shared.open(node.url) }
        menu.add(FilesPanelCopy.reveal) { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        menu.add(FilesPanelCopy.copyPath) { NSPasteboard.general.put(node.url.path) }
        menu.add(FilesPanelCopy.insertPath) { [weak self] in
            self?.actions.insertText(ShellQuoting.escape(node.url.path))
        }
        menu.add(FilesPanelCopy.goToFolder) { [weak self] in self?.changeTerminalDirectory(to: node) }
    }

    private func addEditingItems(for node: FileNode?, in directory: URL, to menu: NSMenu) {
        menu.add(FilesPanelCopy.newFile) { [weak self] in
            self?.operations.createFile(in: directory) { url in self?.actions.openFile(url, false) }
        }
        menu.add(FilesPanelCopy.newFolder) { [weak self] in self?.operations.createFolder(in: directory) }
        guard let node, searchResults == nil else { return }
        menu.add(FilesPanelCopy.rename) { [weak self] in self?.operations.rename(node.url) }
        menu.add(FilesPanelCopy.trash) { [weak self] in self?.operations.moveToTrash(node.url) }
    }
}
