import AppKit
import TerminalCore

final class TextDocumentViewer: NSObject, ViewerContent {
    let view = NSView()
    private(set) var hasUnsavedChanges = false
    private weak var host: ViewerHost?
    private let kind: ViewerKind
    private let language: SyntaxLanguage
    private let editor: CodeEditor
    private var markdown: MarkdownPane?
    private var json: JSONPane?
    private var isTruncated: Bool
    private var encoding: TextEncoding
    private var lineEnding: LineEnding
    private var savedText: NSString
    private let caretLabel = ViewerControls.label()
    private let readOnlyLabel = ViewerControls.label(ViewerCopy.readOnly)

    init(
        kind: ViewerKind, decoded: DecodedText, isTruncated: Bool, theme: ViewerTheme, host: ViewerHost,
        documentURL: URL? = nil
    ) {
        self.kind = kind
        self.isTruncated = isTruncated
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
        switch kind {
        case .markdown: installMarkdown(theme: theme, documentURL: documentURL)
        case .json: json = JSONPane(editor: editor, container: view, theme: theme, host: host)
        default: ViewerControls.fill(view, with: editor.scrollView)
        }
    }

    private func installMarkdown(theme: ViewerTheme, documentURL: URL?) {
        let pane = MarkdownPane(editor: editor, container: view, theme: theme, documentURL: documentURL)
        pane.onModeChange = { [weak self, weak pane] in self?.caretLabel.isHidden = pane?.mode == .preview }
        pane.onOpenFile = { [weak self] url, anchor, inNewTab in
            self?.host?.openLinkedFile(url, anchor: anchor, inNewTab: inNewTab)
        }
        caretLabel.isHidden = true
        markdown = pane
    }

    var accessoryViews: [NSView] {
        (isTruncated ? [readOnlyLabel] : []) + [caretLabel] + (markdown?.accessoryViews ?? json?.accessoryViews ?? [])
    }

    var kindDescription: String {
        if let json { return ViewerCopy.jsonDescription(issue: json.issue, isFormatted: json.isFormatted) }
        return ViewerCopy.textDescription(
            language: language, lineCount: editor.lineStarts.displayLineCount, encoding: encoding,
            lineEnding: lineEnding, isTruncated: isTruncated)
    }

    var isEditable: Bool { !isTruncated }

    var zoomMode: ViewerZoomMode { .text }

    var focusView: NSView? { markdown?.focusView ?? json?.focusView ?? editor.textView }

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
        markdown?.reload()
        json?.reload()
        updateCaret()
    }

    func reveal(line: Int?) {
        guard line != nil else { return }
        markdown?.showSource()
        json?.showSource()
        editor.reveal(line: line)
    }

    func reveal(anchor: String) { markdown?.reveal(anchor: anchor) }

    func apply(theme: ViewerTheme) {
        editor.apply(theme: theme)
        markdown?.apply(theme: theme)
        json?.apply(theme: theme)
    }

    private func textDidChange() {
        let storage = editor.textView.string as NSString
        hasUnsavedChanges = storage.length != savedText.length || !storage.isEqual(to: savedText as String)
        markdown?.textDidChange()
        json?.textDidChange()
        host?.contentStateDidChange()
    }

    private func updateCaret() {
        let caret = editor.caret
        caretLabel.stringValue = ViewerCopy.caret(line: caret.line, column: caret.column)
    }
}
