import AppKit
import InterfaceKit
import SystemProbe
import TerminalCore

extension FilesPanelController: NSOutlineViewDataSource {
    static let cellIdentifier = NSUserInterfaceItemIdentifier("file")
    private static let missingNode = FileNode(
        FileEntry(name: "", url: URL(fileURLWithPath: "/"), isDirectory: false, isPackage: false), resolvedPath: "/")

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let searchResults { return item == nil ? searchResults.count : 0 }
        guard let node = (item as? FileNode) ?? root else { return 0 }
        if node.needsListing { list(node) }
        return node.children?.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let children = item == nil && searchResults != nil ? searchResults : ((item as? FileNode) ?? root)?.children
        guard let children, children.indices.contains(index) else { return Self.missingNode }
        return children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        searchResults == nil && (item as? FileNode)?.isExpandable ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        (item as? FileNode).map { $0.url as NSURL }
    }
}

extension FilesPanelController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any)
        -> String?
    {
        (item as? FileNode)?.name
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? FileNode else { return nil }
        let cell = outlineView.reuse(Self.cellIdentifier) {
            IconTextCellView(identifier: Self.cellIdentifier, iconSize: PanelStyle.iconSize, showsSubtitle: false)
        }
        cell.title.stringValue = node.name
        cell.title.lineBreakMode = .byTruncatingMiddle
        cell.icon.image = icons.icon(for: node.entry)
        cell.isDimmed = node.name.hasPrefix(".")
        cell.trailing.stringValue = node.searchHint ?? sizeText(for: node)
        renderGit(node, in: cell)
        cell.apply(palette: palette)
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        PanelRowView.reused(in: outlineView, palette: palette)
    }

    func redrawGitStatus() {
        forEachVisibleCell { node, cell in
            renderGit(node, in: cell)
            cell.apply(palette: palette)
        }
    }

    func redrawSizes(of paths: Set<String>?) {
        guard paths?.isEmpty != true else { return }
        forEachVisibleCell { node, cell in
            guard node.searchHint == nil, node.hasMeasuredSize, paths?.contains(node.resolvedPath) ?? true else {
                return
            }
            cell.trailing.stringValue = sizeText(for: node)
        }
    }

    private func forEachVisibleCell(_ body: (FileNode, IconTextCellView) -> Void) {
        guard isViewLoaded else { return }
        for row in outline.visibleRows {
            guard let node = node(atRow: row),
                let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? IconTextCellView
            else { continue }
            body(node, cell)
        }
    }

    private func sizeText(for node: FileNode) -> String {
        guard node.hasMeasuredSize else { return node.entry.size.map { FolderSizing.format($0) } ?? "" }
        if folderSizes.size(of: node.resolvedPath) == nil { folderSizes.request(node.resolvedPath) }
        guard let size = folderSizes.displaySize(of: node.resolvedPath) else {
            return folderSizes.isAwaited(node.resolvedPath) ? FilesPanelCopy.measuring : ""
        }
        return FolderSizing.format(size.bytes, isPartial: size.isPartial)
    }

    private func renderGit(_ node: FileNode, in cell: IconTextCellView) {
        let change = git.status?.change(at: node.url.path, isDirectory: node.isExpandable)
        cell.emphasis = change.map(color(for:))
        cell.badge.stringValue =
            change.map { node.isExpandable ? FilesPanelCopy.folderChanges : FilesPanelCopy.gitLetter($0) } ?? ""
        cell.toolTip = [
            node.url.path, change.map { FilesPanelCopy.gitDescription($0, isDirectory: node.isExpandable) },
        ].compactMap { $0 }.joined(separator: "\n")
    }

    private func color(for change: GitChange) -> HexColor {
        switch change {
        case .untracked, .added, .renamed: palette.success
        case .modified: palette.warning
        case .deleted, .conflicted: palette.danger
        }
    }
}
