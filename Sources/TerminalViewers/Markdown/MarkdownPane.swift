import AppKit
import InterfaceKit
import TerminalCore

final class MarkdownPane: NSObject, NSMenuDelegate {
    private enum Layout {
        static let livePreviewDelay: TimeInterval = 0.25
        static let dividerWidth: CGFloat = 1
        static let outlineIndent = 2
    }

    enum Mode: Int {
        case preview
        case split
        case source
    }

    var onModeChange: (() -> Void)?
    var onOpenFile: ((_ url: URL, _ anchor: String?, _ inNewTab: Bool) -> Void)?

    private(set) var mode = Mode.preview
    private let editor: CodeEditor
    private let container: NSView
    private let documentURL: URL?
    private let preview: MarkdownPreview
    private let scrollSync: ScrollSync
    private let livePreview = Debouncer()
    private var dividerColor: NSColor
    private lazy var modeControl = ViewerControls.segmented(
        [ViewerCopy.preview, ViewerCopy.split, ViewerCopy.source], target: self, action: #selector(modeChosen))
    private lazy var outlineButton: NSPopUpButton = {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.controlSize = ViewerControls.controlSize
        button.font = .systemFont(ofSize: ViewerControls.fontSize)
        button.bezelStyle = .push
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.menu?.delegate = self
        button.addItem(withTitle: ViewerCopy.outline)
        return button
    }()

    init(editor: CodeEditor, container: NSView, theme: ViewerTheme, documentURL: URL?) {
        self.editor = editor
        self.container = container
        self.documentURL = documentURL
        dividerColor = theme.divider
        preview = MarkdownPreview(theme: theme, documentURL: documentURL)
        scrollSync = ScrollSync(source: editor.scrollView, preview: preview.scrollView)
        super.init()
        preview.onOpenLink = { [weak self] url in self?.open(url) }
        preview.textView.onToggleTask = { [weak self] ordinal, total in self?.toggleTask(ordinal, of: total) }
        show(.preview)
    }

    var accessoryViews: [NSView] { [outlineButton, modeControl] }

    var focusView: NSView { mode == .preview ? preview.textView : editor.textView }

    func textDidChange() {
        preview.invalidate()
        guard mode == .split else { return }
        livePreview.schedule(after: Layout.livePreviewDelay) { [weak self] in
            guard let self, self.mode == .split else { return }
            self.renderFollowingSource()
        }
    }

    func reload() {
        preview.invalidate()
        if mode != .source { render() }
    }

    func apply(theme: ViewerTheme) {
        dividerColor = theme.divider
        preview.apply(theme: theme)
        if mode != .source { render() }
    }

    func showSource() {
        if mode == .preview { show(.source) }
    }

    func reveal(anchor: String) {
        if mode == .source { show(.preview) }
        whenRendered { $0.preview.scroll(toAnchor: anchor) }
    }

    private func render(then completion: (() -> Void)? = nil) { preview.render(editor.text, then: completion) }

    private func renderFollowingSource() { render { [weak self] in self?.scrollSync.followSource() } }

    private func whenRendered(_ action: @escaping (MarkdownPane) -> Void) {
        guard preview.needsRender else { return action(self) }
        render { [weak self] in self.map(action) }
    }

    @objc private func modeChosen() {
        show(Mode(rawValue: modeControl.selectedSegment) ?? .preview)
        focusView.window?.makeFirstResponder(focusView)
    }

    private func show(_ newMode: Mode) {
        mode = newMode
        modeControl.selectedSegment = newMode.rawValue
        scrollSync.isEnabled = newMode == .split
        onModeChange?()
        switch newMode {
        case .source:
            ViewerControls.fill(container, with: editor.scrollView)
        case .preview:
            if preview.needsRender { render() }
            ViewerControls.fill(container, with: preview.scrollView)
        case .split:
            if preview.needsRender { renderFollowingSource() }
            fillSideBySide(source: editor.scrollView, preview: preview.scrollView)
        }
    }

    private func fillSideBySide(source: NSView, preview: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = dividerColor.cgColor
        for child in [source, divider, preview] {
            child.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(child)
        }
        NSLayoutConstraint.activate([
            source.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            source.topAnchor.constraint(equalTo: container.topAnchor),
            source.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            source.trailingAnchor.constraint(equalTo: divider.leadingAnchor),
            divider.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            divider.widthAnchor.constraint(equalToConstant: Layout.dividerWidth),
            divider.topAnchor.constraint(equalTo: container.topAnchor),
            divider.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            preview.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            preview.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            preview.topAnchor.constraint(equalTo: container.topAnchor),
            preview.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    private func open(_ url: URL) {
        switch MarkdownLink.target(of: url, document: documentURL) {
        case .web(let url):
            NSWorkspace.shared.open(url)
        case .anchor(let anchor):
            reveal(anchor: anchor)
        case .file(let file, let anchor)
        where file.resolvingSymlinksInPath() == documentURL?.resolvingSymlinksInPath():
            if let anchor { reveal(anchor: anchor) }
        case .file(let file, let anchor):
            let inNewTab = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
            onOpenFile?(file, anchor, inNewTab)
        case .unsupported:
            NSSound.beep()
        }
    }

    private func toggleTask(_ ordinal: Int, of total: Int) {
        let marks = MarkdownTasks.marks(in: editor.text)
        guard editor.isEditable, !preview.isRendering, marks.count == total, marks.indices.contains(ordinal) else {
            NSSound.beep()
            return
        }
        let mark = marks[ordinal]
        editor.replace(
            NSRange(location: mark.location, length: 1), with: mark.toggledText,
            actionName: ViewerCopy.toggleTaskAction)
        render()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        let headings = MarkdownOutline.headings(in: editor.text)
        guard let shallowest = headings.map(\.level).min() else {
            menu.addLabel(ViewerCopy.outlineEmpty)
            return
        }
        for (index, heading) in headings.enumerated() {
            let indent = String(repeating: " ", count: (heading.level - shallowest) * Layout.outlineIndent)
            menu.add(indent + heading.title) { [weak self] in self?.goToHeading(index, line: heading.line) }
        }
    }

    private func goToHeading(_ index: Int, line: Int) {
        if mode != .preview { editor.reveal(line: line) }
        guard mode != .source else { return }
        whenRendered { pane in pane.scrollSync.withoutSyncing { pane.preview.scroll(toHeading: index) } }
    }
}
