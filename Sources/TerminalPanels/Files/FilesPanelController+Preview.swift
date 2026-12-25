import AppKit
import InterfaceKit
import QuickLookUI

extension FilesPanelController {
    var selectedRowFrame: NSRect {
        let row = outline.selectedRow
        guard row >= 0, outline.visibleRows.contains(row), let window = outline.window else { return .zero }
        return window.convertToScreen(outline.convert(outline.rect(ofRow: row), to: nil))
    }

    func togglePreview() {
        guard selectedNode != nil else { return }
        preview.toggle()
    }

    func showPreview(of node: FileNode) {
        let row = outline.row(forItem: node)
        guard row >= 0 else { return }
        outline.select(row: row, scrolling: false)
        view.window?.makeFirstResponder(outline)
        preview.show()
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        preview.selectionDidChange()
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { preview.control(panel) }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { preview.release() }
}
