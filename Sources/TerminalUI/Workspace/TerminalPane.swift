import AppKit
import InterfaceKit
import TerminalCore
import TerminalEngine

final class TerminalPane: NSView, WorkspacePane, TerminalSurfaceDelegate {
    private static let defaultTitle = "terminal-h"
    private static let hideDelay: TimeInterval = 0.15

    weak var paneDelegate: WorkspacePaneDelegate?
    private var surface: TerminalSurface
    private let services: WorkspaceServices
    private let input: CommandInputView
    private let findBar = FindBarView()
    private var findBarSize: (width: NSLayoutConstraint, height: NSLayoutConstraint)?
    private var inputHeight: NSLayoutConstraint?
    private var listHeight: NSLayoutConstraint?
    private var editorEnabled: Bool
    private var editorShown = false
    private var hidePending = false
    private var hideGeneration = 0
    private var recordedCommandID: Int?
    private var promptContext: [PromptRun] = []
    private(set) var title = TerminalPane.defaultTitle
    private(set) var workingDirectory: String?

    init(surface: TerminalSurface, workingDirectory: String?, services: WorkspaceServices) {
        self.surface = surface
        self.services = services
        self.workingDirectory = workingDirectory
        editorEnabled = services.config.inputEditor && services.config.shellIntegration
        input = CommandInputView(history: services.history, font: services.editorFont)
        super.init(frame: .zero)
        wantsLayer = true
        surface.delegate = self
        buildLayout()
        wireInput()
        wireFind()
        applyTheme()
        setEditorShown(false)
    }

    required init?(coder: NSCoder) { nil }

    var runningProcessName: String? { surface.runningProcessName }
    var activity: ShellActivity { surface.activity }
    var shellProcessID: Int32? { surface.shellProcessID }

    private var editorTakesInput: Bool { editorShown && !hidePending }

    var isEditingMultilineCommand: Bool { input.isEditing && input.text.contains("\n") }

    func focus() {
        if editorTakesInput { input.focus() } else { surface.focus() }
    }

    func type(_ text: String) {
        if editorTakesInput {
            input.insertAtCaret(text)
        } else {
            surface.insert(text)
        }
    }

    private var shellIsWaiting: Bool {
        activity.isAtPrompt || (!editorEnabled && surface.runningProcessName == nil)
    }

    func run(_ text: String) {
        guard shellIsWaiting else {
            NSSound.beep()
            return
        }
        surface.execute(text)
    }

    @discardableResult
    func changeDirectory(to path: String) -> Bool {
        guard shellIsWaiting else { return false }
        surface.execute("cd " + ShellQuoting.escape(path))
        focus()
        return true
    }

    func branchDidChange(from old: String, to new: String) {
        promptContext = PromptText.replacing(branch: old, with: new, in: promptContext)
        input.setContext(promptContext)
    }

    func perform(_ action: TerminalAction) { surface.perform(action) }

    func terminate() { surface.terminate() }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.background.cgColor
        input.applyTheme()
        findBar.applyTheme()
        findBarSize?.width.constant = FindBarView.size.width
        findBarSize?.height.constant = FindBarView.size.height
    }

    func applyConfig(_ config: AppConfig) {
        editorEnabled = config.inputEditor && config.shellIntegration
        input.applyFont(services.editorFont)
        updateEditorVisibility(immediately: true)
    }

    func showFind() {
        findBar.isHidden = false
        findBar.focus()
        if !findBar.query.isEmpty { surface.find(findBar.query) }
    }

    func findNext() {
        guard !findBar.isHidden else { return showFind() }
        surface.findNext()
    }

    func findPrevious() {
        guard !findBar.isHidden else { return showFind() }
        surface.findPrevious()
    }

    func showHistory() {
        guard editorTakesInput else {
            NSSound.beep()
            return
        }
        input.openHistory()
    }

    private func buildLayout() {
        let content = surface.view
        for view in [content, input, input.list, findBar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let findWidth = findBar.widthAnchor.constraint(equalToConstant: FindBarView.size.width)
        let findHeight = findBar.heightAnchor.constraint(equalToConstant: FindBarView.size.height)
        findBarSize = (findWidth, findHeight)
        let inputHeight = input.heightAnchor.constraint(equalToConstant: 0)
        let listHeight = input.list.heightAnchor.constraint(equalToConstant: 0)
        self.inputHeight = inputHeight
        self.listHeight = listHeight
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: input.topAnchor),
            input.leadingAnchor.constraint(equalTo: leadingAnchor),
            input.trailingAnchor.constraint(equalTo: trailingAnchor),
            input.bottomAnchor.constraint(equalTo: bottomAnchor),
            inputHeight,
            input.list.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            input.list.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            input.list.bottomAnchor.constraint(equalTo: input.topAnchor, constant: -6),
            listHeight,
            findBar.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            findBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            findWidth, findHeight,
        ])
        findBar.isHidden = true
    }

    private func wireInput() {
        input.workingDirectory = { [weak self] in self?.workingDirectory }
        input.onSubmit = { [weak self] command in
            guard let self, self.activity.isAtPrompt else {
                NSSound.beep()
                return
            }
            self.surface.execute(command)
        }
        input.onSendControl = { [weak self] byte in self?.surface.sendControl(byte) }
        input.onHeightChange = { [weak self] in self?.updateHeights() }
        input.onCopyWithoutSelection = { [weak self] in self?.surface.perform(.copy) }
        surface.keyInterceptor = { [weak self] event in self?.redirect(event) ?? false }
        surface.onInputEditorRequest = { [weak self] in
            guard let self, self.editorTakesInput else { return }
            self.input.focus()
        }
        surface.onInputEditorInsert = { [weak self] text in
            guard let self, self.editorTakesInput else { return }
            self.input.insertAtCaret(text)
        }
    }

    private func wireFind() {
        findBar.onQuery = { [weak self] query in self?.surface.find(query) }
        findBar.onNext = { [weak self] in self?.surface.findNext() }
        findBar.onPrevious = { [weak self] in self?.surface.findPrevious() }
        findBar.onClose = { [weak self] in
            guard let self else { return }
            self.findBar.isHidden = true
            self.surface.endFind()
            self.focus()
        }
        surface.onFindStateChange = { [weak self] state in self?.findBar.update(state) }
    }

    private func redirect(_ event: NSEvent) -> Bool {
        guard editorTakesInput else { return false }
        let flags = event.modifierFlags.intersection([.command, .control])
        if flags == .control { return input.handleControlKey(event) }
        guard flags.isEmpty else { return false }
        input.forward(event)
        return true
    }

    private func updateHeights() {
        inputHeight?.constant = editorShown ? input.preferredHeight : 0
        listHeight?.constant = input.list.isHidden ? 0 : input.list.preferredHeight
    }

    private func setEditorShown(_ shown: Bool) {
        let hadFocus = input.isEditing || surface.isFocused
        editorShown = shown
        surface.inputEditorActive = shown
        input.isInteractive = shown
        input.isHidden = !shown
        if !shown { input.closeList() }
        updateHeights()
        guard hadFocus else { return }
        if shown { input.focus() } else { surface.focus() }
    }

    private func updateEditorVisibility(immediately: Bool = false) {
        let wanted = editorEnabled && activity.isAtPrompt
        if wanted {
            let wasPending = hidePending
            hidePending = false
            if !editorShown {
                setEditorShown(true)
            } else if wasPending {
                resumeEditorInput()
            }
            return
        }
        guard editorShown else { return }
        if immediately {
            setEditorShown(false)
            return
        }
        guard !hidePending else { return }
        hidePending = true
        hideGeneration += 1
        let generation = hideGeneration
        suspendEditorInput()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay) { [weak self] in
            guard let self, self.hidePending, self.hideGeneration == generation else { return }
            self.hidePending = false
            if !(self.editorEnabled && self.activity.isAtPrompt) { self.setEditorShown(false) }
        }
    }

    private func suspendEditorInput() {
        let hadFocus = input.isEditing
        surface.inputEditorActive = false
        input.isInteractive = false
        if hadFocus { surface.focus() }
    }

    private func resumeEditorInput() {
        let hadFocus = surface.isFocused
        surface.inputEditorActive = true
        input.isInteractive = true
        if hadFocus { input.focus() }
    }

    func terminalSurface(_ surface: TerminalSurface, didChangeTitle title: String) {
        self.title = title.isEmpty ? Self.defaultTitle : title
        paneDelegate?.paneDidChange(self)
    }

    func terminalSurface(_ surface: TerminalSurface, didChangeWorkingDirectory path: String) {
        workingDirectory = path
        paneDelegate?.paneDidChange(self)
    }

    func terminalSurface(_ surface: TerminalSurface, didChangeActivity activity: ShellActivity) {
        if let id = activity.lastCommandID, id != recordedCommandID, let command = activity.lastCommand {
            recordedCommandID = id
            services.history.record(command, outcome: activity.lastOutcome)
        }
        if activity.isAtPrompt {
            promptContext = PromptText.context(from: surface.shellPrompt ?? "")
            input.setContext(promptContext)
        }
        updateEditorVisibility()
        paneDelegate?.paneDidChange(self)
    }

    func terminalSurface(_ surface: TerminalSurface, openFile url: URL, line: Int?) {
        paneDelegate?.pane(self, openFile: url, line: line, inNewTab: true)
    }

    func terminalSurfaceDidClose(_ surface: TerminalSurface) { paneDelegate?.paneDidTerminate(self) }
    func terminalSurfaceDidFocus(_ surface: TerminalSurface) { paneDelegate?.paneDidBecomeFocused(self) }
}
