import AppKit
import InterfaceKit
import TerminalCore
import TerminalViewers

final class FileViewerPane: NSView, WorkspacePane {
    weak var paneDelegate: WorkspacePaneDelegate?
    private let controller: FileViewerController

    private(set) var isPreview: Bool

    init(url: URL, line: Int?, font: NSFont, isPreview: Bool) {
        self.isPreview = isPreview
        controller = FileViewerController(url: url, line: line, palette: AppTheme.palette, font: font)
        super.init(frame: .zero)
        wantsLayer = true
        let content = controller.view
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        controller.onStateChange = { [weak self] in
            guard let self else { return }
            if self.controller.hasUnsavedChanges { self.isPreview = false }
            self.paneDelegate?.paneDidChange(self)
        }
        controller.onOpenLinkedFile = { [weak self] url, anchor, inNewTab in
            guard let self else { return }
            self.paneDelegate?.pane(self, openFile: url, anchor: anchor, inNewTab: inNewTab)
        }
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    var url: URL { controller.url }
    var title: String { (controller.hasUnsavedChanges ? "● " : "") + controller.displayName }
    var workingDirectory: String? { controller.url.deletingLastPathComponent().path }
    var runningProcessName: String? { nil }
    var unsavedDocumentName: String? { controller.hasUnsavedChanges ? controller.displayName : nil }

    var isReplaceable: Bool { isPreview && !controller.hasUnsavedChanges }

    func keepOpen() { isPreview = false }
    func focus() { controller.focus() }
    func performFind(_ action: NSTextFinder.Action) -> Bool { controller.performFind(action) }
    func terminate() {}
    func zoom(_ step: ViewerZoomStep) -> Bool { controller.zoom(step) }
    func save() { controller.save() }
    func reveal(line: Int?) { controller.reveal(line: line) }
    func reveal(anchor: String) { controller.reveal(anchor: anchor) }
    func applyFont(_ font: NSFont) { controller.apply(font: font) }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.background.cgColor
        controller.apply(palette: AppTheme.palette)
    }
}
