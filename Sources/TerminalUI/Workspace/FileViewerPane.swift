import AppKit
import TerminalCore
import TerminalViewers

final class FileViewerPane: NSView, WorkspacePane {
    weak var paneDelegate: WorkspacePaneDelegate?
    private let controller: FileViewerController

    init(url: URL, line: Int?, font: NSFont) {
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
            self.paneDelegate?.paneDidChange(self)
        }
        controller.onOpenLinkedFile = { [weak self] url, anchor in
            guard let self else { return }
            self.paneDelegate?.pane(self, openFile: url, anchor: anchor)
        }
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    var url: URL { controller.url }
    var title: String { (controller.hasUnsavedChanges ? "● " : "") + controller.displayName }
    var workingDirectory: String? { controller.url.deletingLastPathComponent().path }
    var runningProcessName: String? { nil }
    var statusDescription: String { controller.kindDescription }
    var unsavedDocumentName: String? { controller.hasUnsavedChanges ? controller.displayName : nil }

    func focus() { controller.focus() }
    func performFind(_ action: NSTextFinder.Action) -> Bool { controller.performFind(action) }
    func terminate() {}
    func save() { controller.save() }
    func reveal(line: Int?) { controller.reveal(line: line) }
    func reveal(anchor: String) { controller.reveal(anchor: anchor) }
    func applyFont(_ font: NSFont) { controller.apply(font: font) }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.background.cgColor
        controller.apply(palette: AppTheme.palette)
    }
}
