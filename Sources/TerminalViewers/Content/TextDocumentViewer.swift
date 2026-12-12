import AppKit
import TerminalCore

final class TextDocumentViewer: NSObject, ViewerContent, NSTextViewDelegate {
    enum Layout {
        static let validationDelay: TimeInterval = 0.4
    }

    private enum MarkdownMode: Int {
        case preview
        case source
    }

    let view = NSView()
    private weak var host: ViewerHost?
    private let kind: ViewerKind
    private let documentURL: URL?
    private let language: SyntaxLanguage
    private let isTruncated: Bool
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
    private lazy var formatButton = ViewerControls.button(
        ViewerCopy.format, target: self, action: #selector(toggleFormat))
    private lazy var applyButton = ViewerControls.button(
        ViewerCopy.applyFormat, target: self, action: #selector(applyFormat))

    private var markdownMode = MarkdownMode.preview
    private var markdownScroll: NSScrollView?
    private var markdownView: MarkdownTextView?
    private var markdownNeedsRender = true
    private lazy var modeControl = ViewerControls.segmented(
        [ViewerCopy.preview, ViewerCopy.source], target: self, action: #selector(changeMarkdownMode(_:)))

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

    var accessoryViews: [NSView] {
        var views: [NSView] = []
        if isTruncated { views.append(readOnlyLabel) }
        views.append(caretLabel)
        switch kind {
        case .json: views += [applyButton, formatButton]
        case .markdown: views.append(modeControl)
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

    var focusView: NSView? {
        if kind == .markdown, markdownMode == .preview { return markdownView }
        if isFormatted { return formattedEditor?.textView }
        return editor.textView
    }

    func serializedData() throws -> Data {
        guard !isTruncated else { throw ViewerError(message: ViewerCopy.readOnly) }
        let (data, usedEncoding) = TextFileCodec.encode(editor.text, encoding: encoding, lineEnding: lineEnding)
        encoding = usedEncoding
        return data
    }

    func didSave() {
        savedText = (editor.textView.string as NSString).copy() as? NSString ?? ""
        hasUnsavedChanges = false
    }

    func reload(from url: URL) throws {
        let size = FileStamp.read(url)?.size ?? 0
        let data = try FileLoadPlan.read(url, plan: FileLoadPlan.plan(fileSize: size, kind: kind))
        let decoded = TextFileCodec.decode(data)
        encoding = decoded.encoding
        lineEnding = decoded.lineEnding
        savedText = decoded.text as NSString
        editor.setText(decoded.text, preservingScroll: true)
        hasUnsavedChanges = false
        markdownNeedsRender = true
        if kind == .markdown, markdownMode == .preview { renderMarkdown() }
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
            if markdownMode == .preview { renderMarkdown() }
        }
        if let jsonIssue { editor.markLine(jsonIssue.line, color: theme.danger) }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        if let url, ViewerControls.opensExternally(url) {
            NSWorkspace.shared.open(url)
        } else {
            NSSound.beep()
        }
        return true
    }

    private func textDidChange() {
        let storage = editor.textView.string as NSString
        hasUnsavedChanges = storage.length != savedText.length || !storage.isEqual(to: savedText as String)
        markdownNeedsRender = true
        if kind == .json { validateJSON(after: Layout.validationDelay) }
        host?.contentStateDidChange()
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
        if formatted {
            guard case .success(let pretty) = JSONFormatter.pretty(editor.text) else {
                NSSound.beep()
                return
            }
            formattedText = pretty
            let formattedEditor = self.formattedEditor ?? CodeEditor(language: .json, theme: theme, isEditable: false)
            self.formattedEditor = formattedEditor
            formattedEditor.setText(pretty, preservingScroll: false)
            ViewerControls.fill(view, with: formattedEditor.scrollView)
        } else {
            ViewerControls.fill(view, with: editor.scrollView)
        }
        isFormatted = formatted
        formatButton.title = formatted ? ViewerCopy.original : ViewerCopy.format
        applyButton.isHidden = !formatted || isTruncated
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
        }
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
        scroll.documentView = textView
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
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

    private func renderMarkdown() {
        guard let markdownView else { return }
        let renderer = MarkdownRenderer(style: MarkdownStyle(theme: theme), documentURL: documentURL)
        let rendered = renderer.render(editor.text)
        markdownView.textStorage?.setAttributedString(rendered)
        markdownNeedsRender = false
    }
}
