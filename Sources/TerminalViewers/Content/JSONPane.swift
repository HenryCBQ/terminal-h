import AppKit
import TerminalCore

final class JSONPane: NSObject {
    private static let validationDelay: TimeInterval = 0.4

    private(set) var issue: JSONIssue?
    private(set) var isFormatted = false
    private let editor: CodeEditor
    private let container: NSView
    private weak var host: ViewerHost?
    private var theme: ViewerTheme
    private var formattedEditor: CodeEditor?
    private var formattedText = ""
    private let validation = Debouncer(queue: .global(qos: .userInitiated))
    private var validationGeneration = 0
    private var formatGeneration = 0
    private lazy var formatButton = ViewerControls.button(
        ViewerCopy.format, target: self, action: #selector(toggleFormat))
    private lazy var applyButton = ViewerControls.button(
        ViewerCopy.applyFormat, target: self, action: #selector(applyFormat))

    init(editor: CodeEditor, container: NSView, theme: ViewerTheme, host: ViewerHost?) {
        self.editor = editor
        self.container = container
        self.theme = theme
        self.host = host
        super.init()
        applyButton.isHidden = true
        formatButton.isEnabled = false
        ViewerControls.fill(container, with: editor.scrollView)
        validate(after: 0)
    }

    var accessoryViews: [NSView] { [applyButton, formatButton] }

    var focusView: NSView? { isFormatted ? formattedEditor?.textView : editor.textView }

    func textDidChange() { validate(after: Self.validationDelay) }

    func reload() {
        showSource()
        validate(after: 0)
    }

    func showSource() {
        if isFormatted { setFormatted(false) }
    }

    func apply(theme: ViewerTheme) {
        self.theme = theme
        formattedEditor?.apply(theme: theme)
        if let issue { editor.markLine(issue.line, color: theme.danger) }
    }

    private func validate(after delay: TimeInterval) {
        validationGeneration += 1
        let generation = validationGeneration
        let text = editor.text
        validation.schedule(after: delay) { [weak self] in
            let issue = JSONFormatter.validate(text)
            DispatchQueue.main.async {
                guard let self, self.validationGeneration == generation else { return }
                self.show(issue)
            }
        }
    }

    private func show(_ issue: JSONIssue?) {
        self.issue = issue
        formatButton.isEnabled = issue == nil || isFormatted
        editor.markLine(issue?.line, color: issue == nil ? nil : theme.danger)
        host?.setBanner(issue.map(banner(for:)), slot: .content)
        host?.contentStateDidChange()
    }

    private func banner(for issue: JSONIssue) -> BannerModel {
        let goToLine = BannerAction(title: ViewerCopy.goToLine) { [weak self] in
            self?.showSource()
            self?.editor.reveal(line: issue.line)
        }
        return BannerModel(style: .danger, message: ViewerCopy.jsonError(issue), actions: [goToLine])
    }

    @objc private func toggleFormat() {
        setFormatted(!isFormatted)
    }

    private func setFormatted(_ formatted: Bool) {
        formatGeneration += 1
        guard formatted else { return showFormatted(nil) }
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
            ViewerControls.fill(container, with: formattedEditor.scrollView)
        } else {
            ViewerControls.fill(container, with: editor.scrollView)
        }
        isFormatted = pretty != nil
        formatButton.title = isFormatted ? ViewerCopy.original : ViewerCopy.format
        applyButton.isHidden = !isFormatted || !editor.isEditable
        let focus = focusView
        DispatchQueue.main.async { focus?.window?.makeFirstResponder(focus) }
        host?.contentStateDidChange()
    }

    @objc private func applyFormat() {
        guard isFormatted, editor.isEditable else { return }
        let pretty = formattedText
        setFormatted(false)
        editor.replaceAll(with: pretty, actionName: ViewerCopy.applyFormatAction)
    }
}
