import AppKit
import TerminalCore

final class TextDocumentViewer: NSObject, ViewerContent, NSTextViewDelegate, NSMenuDelegate {
    enum Layout {
        static let validationDelay: TimeInterval = 0.4
        static let anchorMargin: CGFloat = 12
        static let livePreviewDelay: TimeInterval = 0.25
        static let splitDividerWidth: CGFloat = 1
        static let outlineIndent = 2
    }

    private enum MarkdownMode: Int {
        case preview
        case split
        case source
    }

    let view = NSView()
    private weak var host: ViewerHost?
    private let kind: ViewerKind
    private let documentURL: URL?
    private let language: SyntaxLanguage
    private var isTruncated: Bool
    private var theme: ViewerTheme
    private var encoding: TextEncoding
    private var lineEnding: LineEnding
    private let editor: CodeEditor
    private var savedText: NSString
    private(set) var hasUnsavedChanges = false
    private let caretLabel = ViewerControls.label()
    private let readOnlyLabel = ViewerControls.label(ViewerCopy.readOnly)

    private var jsonIssue: JSONIssue?
    private var jsonGeneration = 0
    private var validation: DispatchWorkItem?
    private var formattedEditor: CodeEditor?
    private var formattedText = ""
    private var isFormatted = false
    private var formatGeneration = 0
    private lazy var formatButton = ViewerControls.button(
        ViewerCopy.format, target: self, action: #selector(toggleFormat))
    private lazy var applyButton = ViewerControls.button(
        ViewerCopy.applyFormat, target: self, action: #selector(applyFormat))

    private var markdownMode = MarkdownMode.preview
    private var markdownScroll: NSScrollView?
    private var markdownFrameObserver: NSObjectProtocol?
    private var markdownView: MarkdownTextView?
    private var markdownNeedsRender = true {
        didSet {
            if markdownNeedsRender { textRevision += 1 }
        }
    }
    private var textRevision = 0
    private var markdownRenderingRevision: Int?
    private var markdownCompletions: [() -> Void] = []
    private let markdownQueue = DispatchQueue(label: "terminal-h.viewers.markdown", qos: .userInitiated)
    private lazy var modeControl = ViewerControls.segmented(
        [ViewerCopy.preview, ViewerCopy.split, ViewerCopy.source], target: self,
        action: #selector(changeMarkdownMode(_:)))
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
    private var livePreview: DispatchWorkItem?
    private var scrollObservers: [NSObjectProtocol] = []
    private var isSyncingScroll = false

    init(
        kind: ViewerKind, decoded: DecodedText, isTruncated: Bool, theme: ViewerTheme, host: ViewerHost,
        documentURL: URL? = nil
    ) {
        self.kind = kind
        self.documentURL = documentURL
        self.isTruncated = isTruncated
        self.theme = theme
        self.host = host
        encoding = decoded.encoding
        lineEnding = decoded.lineEnding
        switch kind {
        case .json: language = .json
        case .markdown: language = .markdown
        case .text(let detected): language = detected
        default: language = .plain
        }
        editor = CodeEditor(language: language, theme: theme, isEditable: !isTruncated)
        savedText = decoded.text as NSString
        super.init()
        editor.setText(decoded.text, preservingScroll: false)
        editor.onTextChange = { [weak self] in self?.textDidChange() }
        editor.onSelectionChange = { [weak self] in self?.updateCaret() }
        updateCaret()
        if kind == .markdown {
            modeControl.selectedSegment = MarkdownMode.preview.rawValue
            showMarkdown(.preview)
        } else {
            ViewerControls.fill(view, with: editor.scrollView)
        }
        if kind == .json {
            applyButton.isHidden = true
            formatButton.isEnabled = false
            validateJSON(after: 0)
        }
    }

    deinit {
        markdownFrameObserver.map(NotificationCenter.default.removeObserver)
        scrollObservers.forEach(NotificationCenter.default.removeObserver)
    }

    var accessoryViews: [NSView] {
        var views: [NSView] = []
        if isTruncated { views.append(readOnlyLabel) }
        views.append(caretLabel)
        switch kind {
        case .json: views += [applyButton, formatButton]
        case .markdown: views += [outlineButton, modeControl]
        default: break
        }
        return views
    }

    var kindDescription: String {
        if kind == .json {
            return ViewerCopy.jsonDescription(issue: jsonIssue, isFormatted: isFormatted)
        }
        return ViewerCopy.textDescription(
            language: language, lineCount: editor.lineStarts.displayLineCount, encoding: encoding,
            lineEnding: lineEnding, isTruncated: isTruncated)
    }

    var isEditable: Bool { !isTruncated }

    var zoomMode: ViewerZoomMode { .text }

    var focusView: NSView? {
        if kind == .markdown, markdownMode == .preview { return markdownView }
        if isFormatted { return formattedEditor?.textView }
        return editor.textView
    }

    func serializedData() throws -> Data {
        guard !isTruncated else { throw ViewerError(message: ViewerCopy.readOnly) }
        guard let data = TextFileCodec.encode(editor.text, encoding: encoding, lineEnding: lineEnding) else {
            throw UnrepresentableTextError(encoding: encoding)
        }
        return data
    }

    func useUTF8Encoding() {
        encoding = .utf8(byteOrderMark: false)
        host?.contentStateDidChange()
    }

    func didSave() {
        savedText = (editor.textView.string as NSString).copy() as? NSString ?? ""
        hasUnsavedChanges = false
    }

    func reloadTask(from url: URL) -> ViewerReload {
        let kind = kind
        return { [weak self] in
            let size = FileStamp.size(of: url) ?? 0
            let plan = FileLoadPlan.plan(fileSize: size, kind: kind)
            let decoded = TextFileCodec.decode(try FileLoadPlan.read(url, plan: plan))
            return { self?.apply(decoded, plan: plan, fileSize: size) }
        }
    }

    private func apply(_ decoded: DecodedText, plan: FileLoadPlan, fileSize: Int64) {
        isTruncated = plan.isTruncated
        editor.isEditable = !plan.isTruncated
        host?.setBanner(
            plan.isTruncated
                ? BannerModel(
                    style: .info,
                    message: ViewerCopy.truncatedNotice(
                        fileSize: fileSize, shown: plan.readLength ?? FileLoadPlan.truncatedLength), actions: [])
                : nil,
            slot: .notice)
        encoding = decoded.encoding
        lineEnding = decoded.lineEnding
        savedText = decoded.text as NSString
        editor.setText(decoded.text, preservingScroll: true)
        hasUnsavedChanges = false
        markdownNeedsRender = true
        if kind == .markdown, markdownMode != .source { renderMarkdown() }
        if kind == .json {
            if isFormatted { setFormatted(false) }
            validateJSON(after: 0)
        }
        updateCaret()
    }

    func reveal(line: Int?) {
        guard line != nil else { return }
        if kind == .markdown, markdownMode == .preview {
            modeControl.selectedSegment = MarkdownMode.source.rawValue
            showMarkdown(.source)
        }
        if isFormatted { setFormatted(false) }
        editor.reveal(line: line)
    }

    func apply(theme: ViewerTheme) {
        self.theme = theme
        editor.apply(theme: theme)
        formattedEditor?.apply(theme: theme)
        if let markdownView {
            styleMarkdownView(markdownView)
            markdownNeedsRender = true
            if markdownMode != .source { renderMarkdown() }
        }
        if let jsonIssue { editor.markLine(jsonIssue.line, color: theme.danger) }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) else {
            NSSound.beep()
            return true
        }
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
            host?.openLinkedFile(file, anchor: anchor, inNewTab: inNewTab)
        case .unsupported:
            NSSound.beep()
        }
        return true
    }

    private func toggleTask(_ ordinal: Int, of total: Int) {
        let marks = MarkdownTasks.marks(in: editor.text)
        guard editor.isEditable, !isTruncated, markdownRenderingRevision == nil, marks.count == total,
            marks.indices.contains(ordinal)
        else {
            NSSound.beep()
            return
        }
        let mark = marks[ordinal]
        editor.replace(
            NSRange(location: mark.location, length: 1), with: mark.toggledText, actionName: ViewerCopy.toggleTaskAction
        )
        renderMarkdown()
    }

    func reveal(anchor: String) {
        guard kind == .markdown else { return }
        if markdownMode == .source {
            modeControl.selectedSegment = MarkdownMode.preview.rawValue
            showMarkdown(.preview)
        }
        guard !markdownNeedsRender else {
            renderMarkdown { [weak self] in self?.scrollPreview(to: anchor) }
            return
        }
        scrollPreview(to: anchor)
    }

    private func scrollPreview(to anchor: String) {
        guard let storage = markdownView?.textStorage,
            let location = MarkdownRenderer.anchorLocation(anchor, in: storage)
        else {
            NSSound.beep()
            return
        }
        scrollPreview(toLocation: location)
    }

    private func scrollPreview(toLocation location: Int) {
        guard let markdownView, let layout = markdownView.layoutManager, let container = markdownView.textContainer
        else { return }
        let glyphs = layout.glyphRange(
            forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        layout.ensureLayout(forGlyphRange: NSRange(location: 0, length: NSMaxRange(glyphs)))
        let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let top = max(0, rect.minY + markdownView.textContainerOrigin.y - Layout.anchorMargin)
        markdownView.scroll(NSPoint(x: 0, y: top))
        markdownView.setSelectedRange(NSRange(location: location, length: 0))
    }

    private func textDidChange() {
        let storage = editor.textView.string as NSString
        hasUnsavedChanges = storage.length != savedText.length || !storage.isEqual(to: savedText as String)
        markdownNeedsRender = true
        if kind == .json { validateJSON(after: Layout.validationDelay) }
        if kind == .markdown, markdownMode == .split { renderMarkdownSoon() }
        host?.contentStateDidChange()
    }

    private func renderMarkdownSoon() {
        livePreview?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.markdownMode == .split else { return }
            self.renderMarkdown { [weak self] in self?.syncScroll(fromSource: true) }
        }
        livePreview = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.livePreviewDelay, execute: work)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        let headings = MarkdownOutline.headings(in: editor.text)
        guard !headings.isEmpty else {
            let empty = NSMenuItem(title: ViewerCopy.outlineEmpty, action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        let shallowest = headings.map(\.level).min() ?? 1
        for (index, heading) in headings.enumerated() {
            let indent = String(repeating: " ", count: (heading.level - shallowest) * Layout.outlineIndent)
            let item = NSMenuItem(title: indent + heading.title, action: #selector(goToHeading(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.representedObject = heading.line
            menu.addItem(item)
        }
    }

    @objc private func goToHeading(_ sender: NSMenuItem) {
        guard let line = sender.representedObject as? Int else { return }
        if markdownMode != .preview { editor.reveal(line: line) }
        guard markdownMode != .source else { return }
        let index = sender.tag
        let scroll = { [weak self] in
            guard let self else { return }
            self.isSyncingScroll = true
            self.scrollPreview(toHeading: index)
            self.isSyncingScroll = false
        }
        if markdownNeedsRender { renderMarkdown(then: scroll) } else { scroll() }
    }

    private func scrollPreview(toHeading index: Int) {
        guard let markdownView, let storage = markdownView.textStorage else { return }
        var locations: [Int] = []
        storage.enumerateAttribute(.markdownAnchor, in: NSRange(location: 0, length: storage.length)) {
            value, range, _ in
            if value is String { locations.append(range.location) }
        }
        guard locations.indices.contains(index) else {
            NSSound.beep()
            return
        }
        scrollPreview(toLocation: locations[index])
    }

    private func updateCaret() {
        let caret = editor.caret
        caretLabel.stringValue = ViewerCopy.caret(line: caret.line, column: caret.column)
    }

    private func validateJSON(after delay: TimeInterval) {
        validation?.cancel()
        jsonGeneration += 1
        let generation = jsonGeneration
        let text = editor.text
        let work = DispatchWorkItem { [weak self] in
            let issue = JSONFormatter.validate(text)
            DispatchQueue.main.async {
                guard let self, self.jsonGeneration == generation else { return }
                self.showJSONIssue(issue)
            }
        }
        validation = work
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func showJSONIssue(_ issue: JSONIssue?) {
        jsonIssue = issue
        formatButton.isEnabled = issue == nil || isFormatted
        if let issue {
            editor.markLine(issue.line, color: theme.danger)
            host?.setBanner(
                BannerModel(
                    style: .danger, message: ViewerCopy.jsonError(issue),
                    actions: [
                        BannerAction(title: ViewerCopy.goToLine) { [weak self] in self?.reveal(line: issue.line) }
                    ]), slot: .content)
        } else {
            editor.markLine(nil, color: nil)
            host?.setBanner(nil, slot: .content)
        }
        host?.contentStateDidChange()
    }

    @objc private func toggleFormat() {
        setFormatted(!isFormatted)
    }

    private func setFormatted(_ formatted: Bool) {
        guard formatted else {
            formatGeneration += 1
            showFormatted(nil)
            return
        }
        formatGeneration += 1
        let generation = formatGeneration
        let source = editor.text
        formatButton.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = JSONFormatter.pretty(source)
            DispatchQueue.main.async {
                guard let self, self.formatGeneration == generation else { return }
                self.formatButton.isEnabled = true
                guard case .success(let pretty) = result else {
                    NSSound.beep()
                    return
                }
                self.showFormatted(pretty)
            }
        }
    }

    private func showFormatted(_ pretty: String?) {
        if let pretty {
            formattedText = pretty
            let formattedEditor = self.formattedEditor ?? CodeEditor(language: .json, theme: theme, isEditable: false)
            self.formattedEditor = formattedEditor
            formattedEditor.setText(pretty, preservingScroll: false)
            ViewerControls.fill(view, with: formattedEditor.scrollView)
        } else {
            ViewerControls.fill(view, with: editor.scrollView)
        }
        isFormatted = pretty != nil
        formatButton.title = isFormatted ? ViewerCopy.original : ViewerCopy.format
        applyButton.isHidden = !isFormatted || isTruncated
        let focus = focusView
        DispatchQueue.main.async { focus?.window?.makeFirstResponder(focus) }
        host?.contentStateDidChange()
    }

    @objc private func applyFormat() {
        guard isFormatted, !isTruncated else { return }
        let pretty = formattedText
        setFormatted(false)
        editor.replaceAll(with: pretty, actionName: ViewerCopy.applyFormatAction)
    }

    @objc private func changeMarkdownMode(_ sender: NSSegmentedControl) {
        showMarkdown(MarkdownMode(rawValue: sender.selectedSegment) ?? .preview)
        let focus = focusView
        focus?.window?.makeFirstResponder(focus)
    }

    private func showMarkdown(_ mode: MarkdownMode) {
        markdownMode = mode
        caretLabel.isHidden = mode == .preview
        switch mode {
        case .source:
            ViewerControls.fill(view, with: editor.scrollView)
        case .preview:
            let scroll = markdownScroll ?? makeMarkdownView()
            if markdownNeedsRender { renderMarkdown() }
            ViewerControls.fill(view, with: scroll)
        case .split:
            let scroll = markdownScroll ?? makeMarkdownView()
            if markdownNeedsRender { renderMarkdown { [weak self] in self?.syncScroll(fromSource: true) } }
            fillSideBySide(source: editor.scrollView, preview: scroll)
            observeScrolling(of: scroll)
        }
    }

    private func fillSideBySide(source: NSView, preview: NSView) {
        view.subviews.forEach { $0.removeFromSuperview() }
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = theme.divider.cgColor
        for child in [source, divider, preview] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            source.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            source.topAnchor.constraint(equalTo: view.topAnchor),
            source.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            source.trailingAnchor.constraint(equalTo: divider.leadingAnchor),
            divider.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            divider.widthAnchor.constraint(equalToConstant: Layout.splitDividerWidth),
            divider.topAnchor.constraint(equalTo: view.topAnchor),
            divider.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            preview.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            preview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            preview.topAnchor.constraint(equalTo: view.topAnchor),
            preview.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func observeScrolling(of preview: NSScrollView) {
        guard scrollObservers.isEmpty else { return }
        preview.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        scrollObservers = [
            center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: editor.scrollView.contentView, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.syncScroll(fromSource: true) } },
            center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: preview.contentView, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.syncScroll(fromSource: false) } },
        ]
    }

    private func syncScroll(fromSource: Bool) {
        guard markdownMode == .split, !isSyncingScroll, let markdownScroll else { return }
        let origin = fromSource ? editor.scrollView : markdownScroll
        let target = fromSource ? markdownScroll : editor.scrollView
        guard let fraction = Self.scrollFraction(of: origin) else { return }
        isSyncingScroll = true
        Self.scroll(target, toFraction: fraction)
        isSyncingScroll = false
    }

    private static func scrollFraction(of scroll: NSScrollView) -> CGFloat? {
        guard let document = scroll.documentView else { return nil }
        let range = document.frame.height - scroll.contentView.bounds.height
        guard range > 0 else { return nil }
        return min(max(scroll.contentView.bounds.origin.y / range, 0), 1)
    }

    private static func scroll(_ scroll: NSScrollView, toFraction fraction: CGFloat) {
        guard let document = scroll.documentView else { return }
        let range = max(document.frame.height - scroll.contentView.bounds.height, 0)
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.origin.x, y: range * fraction))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func makeMarkdownView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let textView = MarkdownTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.delegate = self
        textView.onToggleTask = { [weak self] ordinal, total in self?.toggleTask(ordinal, of: total) }
        scroll.documentView = textView
        scroll.contentView.postsFrameChangedNotifications = true
        markdownFrameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak textView, weak scroll] _ in
            MainActor.assumeIsolated {
                guard let textView, let scroll else { return }
                let width = scroll.contentView.bounds.width
                if textView.frame.width != width {
                    textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
                }
            }
        }
        markdownScroll = scroll
        markdownView = textView
        styleMarkdownView(textView)
        return scroll
    }

    private func styleMarkdownView(_ textView: MarkdownTextView) {
        textView.metrics = MarkdownStyle(theme: theme)
        textView.backgroundColor = theme.background
        markdownScroll?.backgroundColor = theme.background
        textView.codeBackground = theme.subtleFill
        textView.quoteBar = theme.divider.blended(withFraction: 0.4, of: theme.muted) ?? theme.muted
        textView.ruleColor = theme.divider
        textView.selectedTextAttributes = [.backgroundColor: theme.selection]
        textView.linkTextAttributes = [
            .foregroundColor: theme.accent, .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
    }

    private func renderMarkdown(then completion: (() -> Void)? = nil) {
        guard let markdownView else { return }
        if let completion { markdownCompletions.append(completion) }
        guard markdownRenderingRevision != textRevision else { return }
        markdownRenderingRevision = textRevision
        let revision = textRevision
        let renderer = MarkdownRenderer(style: MarkdownStyle(theme: theme), documentURL: documentURL)
        let text = editor.text
        markdownQueue.async { [weak self, weak markdownView] in
            let rendered = renderer.render(text)
            DispatchQueue.main.async {
                guard let self, let markdownView, self.textRevision == revision else { return }
                let position = markdownView.readingPosition
                markdownView.textStorage?.setAttributedString(rendered)
                markdownView.restore(position)
                self.markdownNeedsRender = false
                self.markdownRenderingRevision = nil
                let completions = self.markdownCompletions
                self.markdownCompletions = []
                completions.forEach { $0() }
            }
        }
    }
}
