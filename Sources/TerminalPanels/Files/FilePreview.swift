import AppKit
import QuickLookUI

final class FilePreview: NSObject {
    private let file: () -> URL?
    private let sourceFrame: () -> NSRect
    private let onKey: (NSEvent) -> Void

    init(
        file: @escaping () -> URL?, sourceFrame: @escaping () -> NSRect, onKey: @escaping (NSEvent) -> Void
    ) {
        self.file = file
        self.sourceFrame = sourceFrame
        self.onKey = onKey
    }

    deinit { release() }

    private var controlledPanel: QLPreviewPanel? {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
            panel.dataSource === self
        else { return nil }
        return panel
    }

    func toggle() {
        if let panel = controlledPanel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    func show() { QLPreviewPanel.shared()?.makeKeyAndOrderFront(nil) }

    func close() {
        guard let panel = controlledPanel else { return }
        release()
        panel.orderOut(nil)
    }

    func selectionDidChange() {
        guard let panel = controlledPanel, panel.isVisible else { return }
        panel.reloadData()
    }

    func control(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func release() {
        guard let panel = controlledPanel else { return }
        panel.dataSource = nil
        panel.delegate = nil
    }
}

extension FilePreview: QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { file() == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        file().map { $0 as NSURL }
    }
}

extension FilePreview: QLPreviewPanelDelegate {
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown,
            event.specialKey == .upArrow || event.specialKey == .downArrow
        else { return false }
        onKey(event)
        return true
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        sourceFrame()
    }
}
