import AppKit
import TerminalCore

final class CommandTextView: NSTextView {
    var keyHandler: ((NSEvent) -> Bool)?
    var copyWithoutSelection: (() -> Void)?

    override func copy(_ sender: Any?) {
        if selectedRange().length == 0 {
            copyWithoutSelection?()
        } else {
            super.copy(sender)
        }
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        if let keyHandler, keyHandler(event) { return }
        super.keyDown(with: event)
    }
}

final class CommandInputView: NSView, NSTextViewDelegate {
    private enum ListMode: Equatable {
        case history
        case completion(CompletionToken)
    }

    private enum Layout {
        static let horizontalInset: CGFloat = 14
        static let verticalInset: CGFloat = 11
        static let maximumLines: CGFloat = 8
        static let contextSpacing: CGFloat = 6
        static let contextSizeDelta: CGFloat = 1.5
        static let inactiveAlpha: CGFloat = 0.55
    }

    private static let placeholderText =
        "Escribe un comando   ⇧↵ nueva línea · ⌃R historial · ⇥ completar · → aceptar sugerencia"

    var onSubmit: ((String) -> Void)?
    var onSendControl: ((UInt8) -> Void)?
    var onHeightChange: (() -> Void)?
    var onCopyWithoutSelection: (() -> Void)?
    var workingDirectory: () -> String? = { nil }

    let list = SuggestionListView()
    private let history: CommandHistory
    private let textView = CommandTextView()
    private let textScroll = NSScrollView()
    private let promptGlyph = NSTextField(labelWithString: "❯")
    private let contextLabel = NSTextField(labelWithString: "")
    private var contextRuns: [PromptRun] = []
    private let ghost = NSTextField(labelWithString: "")
    private let placeholder = NSTextField(labelWithString: CommandInputView.placeholderText)
    private var font: NSFont
    private var historyIndex: Int?
    private var historyPrefix = ""
    private var listMode: ListMode?
    private var completionCandidates: [CompletionCandidate] = []
    private var completionGeneration = 0
    private static let completionQueue = DispatchQueue(label: "terminal-h.completion", qos: .userInitiated)
    private var historyMatches: [String] = []
    private var historyGeneration = 0
    private var applyingHighlight = false

    init(history: CommandHistory, font: NSFont) {
        self.history = history
        self.font = font
        super.init(frame: .zero)
        wantsLayer = true
        configureTextView()
        promptGlyph.font = .systemFont(ofSize: font.pointSize, weight: .bold)
        for label in [ghost, placeholder] {
            label.isSelectable = false
            label.lineBreakMode = .byClipping
        }
        contextLabel.isSelectable = false
        contextLabel.lineBreakMode = .byTruncatingTail
        contextLabel.isHidden = true
        addSubview(contextLabel)
        addSubview(promptGlyph)
        addSubview(textScroll)
        textView.addSubview(ghost)
        textView.addSubview(placeholder)
        list.isHidden = true
        list.onChoose = { [weak self] index in self?.chooseListItem(index) }
        applyTheme()
        applyFont(font)
    }

    required init?(coder: NSCoder) { nil }

    var text: String {
        get { textView.string }
        set {
            let whole = NSRange(location: 0, length: (textView.string as NSString).length)
            if textView.shouldChangeText(in: whole, replacementString: newValue) {
                textView.replaceCharacters(in: whole, with: newValue)
                textView.didChangeText()
            } else {
                textView.string = newValue
                textView.undoManager?.removeAllActions(withTarget: textView)
                textDidChange(Notification(name: NSText.didChangeNotification))
            }
            textView.setSelectedRange(NSRange(location: (newValue as NSString).length, length: 0))
        }
    }

    func insertAtCaret(_ value: String) {
        focus()
        let selection = textView.selectedRange()
        guard textView.shouldChangeText(in: selection, replacementString: value) else { return }
        textView.replaceCharacters(in: selection, with: value)
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: selection.location + (value as NSString).length, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    var isEditing: Bool { window?.firstResponder === textView }

    var isInteractive = true {
        didSet {
            guard isInteractive != oldValue else { return }
            textView.isEditable = isInteractive
            textView.isSelectable = isInteractive
            alphaValue = isInteractive ? 1 : Layout.inactiveAlpha
            if !isInteractive {
                completionGeneration += 1
                closeList()
            }
        }
    }

    func setContext(_ runs: [PromptRun]) {
        guard runs != contextRuns else { return }
        contextRuns = runs
        renderContext()
        needsLayout = true
        onHeightChange?()
    }

    private var contextFont: NSFont {
        let size = max(font.pointSize - Layout.contextSizeDelta, 11)
        return NSFont(descriptor: font.fontDescriptor, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    private var contextHeight: CGFloat {
        guard !contextRuns.isEmpty else { return 0 }
        let contextFont = contextFont
        return ceil(contextFont.ascender - contextFont.descender + contextFont.leading) + Layout.contextSpacing
    }

    private func renderContext() {
        contextLabel.isHidden = contextRuns.isEmpty
        let regular = contextFont
        let bold = NSFontManager.shared.convert(regular, toHaveTrait: .boldFontMask)
        let text = NSMutableAttributedString()
        for run in contextRuns {
            let color = run.color.map(AppTheme.color(for:)) ?? AppTheme.muted
            text.append(
                NSAttributedString(
                    string: run.text,
                    attributes: [
                        .font: run.bold ? bold : regular,
                        .foregroundColor: run.dim ? color.withAlphaComponent(0.6) : color,
                    ]))
        }
        contextLabel.attributedStringValue = text
    }

    var preferredHeight: CGFloat {
        let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
        var height = lineHeight
        if let layout = textView.layoutManager, let container = textView.textContainer {
            layout.ensureLayout(for: container)
            height = max(layout.usedRect(for: container).height, lineHeight)
        }
        return min(height, lineHeight * Layout.maximumLines) + 2 * Layout.verticalInset + 1 + contextHeight
    }

    func focus() {
        history.loadIfNeeded()
        window?.makeFirstResponder(textView)
    }

    func forward(_ event: NSEvent) {
        focus()
        textView.keyDown(with: event)
    }

    func applyFont(_ newFont: NSFont) {
        font = newFont
        textView.font = newFont
        textView.typingAttributes = [.font: newFont, .foregroundColor: AppTheme.foreground]
        ghost.font = newFont
        placeholder.font = .systemFont(ofSize: max(newFont.pointSize - 1, 12))
        promptGlyph.font = .systemFont(ofSize: newFont.pointSize, weight: .heavy)
        renderContext()
        highlight()
        needsLayout = true
        onHeightChange?()
    }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        promptGlyph.textColor = AppTheme.accent
        ghost.textColor = AppTheme.muted.withAlphaComponent(0.75)
        placeholder.textColor = AppTheme.muted.withAlphaComponent(0.8)
        textView.insertionPointColor = AppTheme.accent
        textView.selectedTextAttributes = [.backgroundColor: AppTheme.selection]
        list.applyTheme()
        renderContext()
        highlight()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        AppTheme.divider.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override func layout() {
        super.layout()
        let glyphSize = promptGlyph.intrinsicContentSize
        let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
        let contextOffset = contextHeight
        if contextOffset > 0 {
            let height = contextOffset - Layout.contextSpacing
            contextLabel.frame = NSRect(
                x: Layout.horizontalInset, y: bounds.height - Layout.verticalInset - height,
                width: max(bounds.width - 2 * Layout.horizontalInset, 10), height: height)
        }
        promptGlyph.frame = NSRect(
            x: Layout.horizontalInset,
            y: bounds.height - Layout.verticalInset - contextOffset - lineHeight / 2 - glyphSize.height / 2 - 1,
            width: glyphSize.width, height: glyphSize.height)
        let x = promptGlyph.frame.maxX + 8
        let textFrame = NSRect(
            x: x, y: Layout.verticalInset, width: max(bounds.width - x - Layout.horizontalInset, 10),
            height: max(bounds.height - 2 * Layout.verticalInset - 1 - contextOffset, lineHeight))
        textScroll.frame = textFrame
        textView.minSize = NSSize(width: 0, height: textFrame.height)
        textView.setFrameSize(
            NSSize(width: textScroll.contentSize.width, height: max(textView.frame.height, textFrame.height)))
        textView.sizeToFit()
        textView.scrollRangeToVisible(textView.selectedRange())
        updateGhost()
    }

    private func configureTextView() {
        textView.delegate = self
        textView.isRichText = false
        textView.drawsBackground = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textScroll.documentView = textView
        textScroll.drawsBackground = false
        textScroll.borderType = .noBorder
        textScroll.hasVerticalScroller = true
        textScroll.hasHorizontalScroller = false
        textScroll.autohidesScrollers = true
        textScroll.scrollerStyle = .overlay
        textView.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        textView.copyWithoutSelection = { [weak self] in self?.onCopyWithoutSelection?() }
    }

    func handleControlKey(_ event: NSEvent) -> Bool {
        guard isInteractive else { return false }
        return handleKey(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags == .control, let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch key {
        case "r":
            toggleHistory()
            return true
        case "c":
            if text.isEmpty { onSendControl?(0x03) } else { clear() }
            return true
        case "d":
            guard text.isEmpty else { return false }
            onSendControl?(0x04)
            return true
        case "l":
            onSendControl?(0x0C)
            return true
        case "u":
            clear()
            return true
        default:
            return false
        }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)):
            if listMode != nil, list.selectedIndex >= 0 {
                chooseListItem(list.selectedIndex)
                return true
            }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            submit()
            return true
        case #selector(insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        case #selector(insertTab(_:)):
            complete()
            return true
        case #selector(cancelOperation(_:)):
            if listMode != nil {
                closeList()
            } else if !ghost.isHidden {
                ghost.isHidden = true
            } else {
                clear()
            }
            return true
        case #selector(moveUp(_:)):
            if listMode != nil {
                list.moveSelection(by: -1)
                return true
            }
            guard isOnFirstLine else { return false }
            stepHistory(older: true)
            return true
        case #selector(moveDown(_:)):
            if listMode != nil {
                list.moveSelection(by: 1)
                return true
            }
            guard isOnLastLine, historyIndex != nil else { return false }
            stepHistory(older: false)
            return true
        case #selector(moveRight(_:)), #selector(moveToEndOfLine(_:)), #selector(moveToEndOfParagraph(_:)):
            guard isCaretAtEnd, let suggestion = currentSuggestion else { return false }
            text = suggestion
            return true
        default:
            return false
        }
    }

    func textDidChange(_ notification: Notification) {
        guard !applyingHighlight else { return }
        historyIndex = nil
        highlight()
        switch listMode {
        case .history: refreshHistoryList()
        case .completion: closeList()
        case nil: break
        }
        updateGhost()
        onHeightChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) { updateGhost() }

    private var isCaretAtEnd: Bool {
        let selection = textView.selectedRange()
        return selection.length == 0 && selection.location == (textView.string as NSString).length
    }

    private var isOnFirstLine: Bool {
        guard let fragment = lineFragment(containing: textView.selectedRange().location) else { return false }
        return fragment.location == 0
    }

    private var isOnLastLine: Bool {
        let selection = textView.selectedRange()
        guard let layoutManager = textView.layoutManager,
            let fragment = lineFragment(containing: selection.location + selection.length)
        else { return true }
        return NSMaxRange(fragment) >= layoutManager.numberOfGlyphs && !textView.string.hasSuffix("\n")
    }

    private func lineFragment(containing location: Int) -> NSRange? {
        guard let layoutManager = textView.layoutManager else { return nil }
        let length = (textView.string as NSString).length
        let glyphs = layoutManager.numberOfGlyphs
        guard length > 0, glyphs > 0 else { return NSRange(location: 0, length: 0) }
        if location >= length, textView.string.hasSuffix("\n") { return nil }
        let glyph = min(layoutManager.glyphIndexForCharacter(at: min(location, length - 1)), glyphs - 1)
        var fragment = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &fragment)
        return fragment
    }

    private var currentSuggestion: String? {
        guard !text.isEmpty else { return nil }
        return history.list.suggestion(for: text)
    }

    private func submit() {
        guard isInteractive else { return }
        let command = text
        closeList()
        historyIndex = nil
        textView.string = ""
        textView.undoManager?.removeAllActions()
        highlight()
        updateGhost()
        onHeightChange?()
        if !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { history.record(command) }
        onSubmit?(command)
    }

    private func clear() {
        historyIndex = nil
        closeList()
        let range = NSRange(location: 0, length: (textView.string as NSString).length)
        guard range.length > 0, textView.shouldChangeText(in: range, replacementString: "") else { return }
        textView.replaceCharacters(in: range, with: "")
        textView.didChangeText()
        textView.undoManager?.setActionName("Borrar")
    }

    private func stepHistory(older: Bool) {
        history.loadIfNeeded()
        if historyIndex == nil { historyPrefix = text }
        if let found = history.list.step(from: historyIndex, prefix: historyPrefix, older: older) {
            historyIndex = found.index
            replaceTextKeepingHistory(found.command)
        } else if !older {
            historyIndex = nil
            replaceTextKeepingHistory(historyPrefix)
        } else {
            NSSound.beep()
        }
    }

    private func replaceTextKeepingHistory(_ value: String) {
        let index = historyIndex
        text = value
        historyIndex = index
    }

    private func highlight() {
        guard let storage = textView.textStorage else { return }
        applyingHighlight = true
        defer { applyingHighlight = false }
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes([.font: font, .foregroundColor: AppTheme.foreground], range: whole)
        for token in ShellCommandHighlighter.tokens(in: storage.string) {
            let range = NSRange(location: token.range.lowerBound, length: token.range.count)
            guard NSMaxRange(range) <= storage.length else { continue }
            storage.addAttribute(.foregroundColor, value: SyntaxColors.color(for: token.kind), range: range)
        }
        for command in ShellCommandHighlighter.commandNames(in: storage.string) {
            let range = NSRange(location: command.range.lowerBound, length: command.range.count)
            guard NSMaxRange(range) <= storage.length else { continue }
            let known = history.isKnownCommand(command.name)
            storage.addAttribute(.foregroundColor, value: known ? AppTheme.success : AppTheme.foreground, range: range)
            if known { storage.addAttribute(.font, value: boldFont, range: range) }
        }
        storage.endEditing()
        textView.typingAttributes = [.font: font, .foregroundColor: AppTheme.foreground]
    }

    private var boldFont: NSFont { NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }

    private func updateGhost() {
        placeholder.isHidden = !text.isEmpty
        if !placeholder.isHidden {
            let size = placeholder.intrinsicContentSize
            let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
            placeholder.frame = NSRect(
                x: 0, y: (lineHeight - size.height) / 2, width: max(textView.bounds.width, 0), height: size.height)
        }
        guard isCaretAtEnd, listMode == nil, let suggestion = currentSuggestion,
            let layout = textView.layoutManager, let container = textView.textContainer
        else {
            ghost.isHidden = true
            return
        }
        let remainder = String(suggestion.dropFirst(text.count))
        guard !remainder.contains("\n") else {
            ghost.isHidden = true
            return
        }
        let length = (textView.string as NSString).length
        let glyph = layout.glyphIndexForCharacter(at: max(length - 1, 0))
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        ghost.stringValue = remainder
        let size = ghost.intrinsicContentSize
        ghost.frame = NSRect(
            x: rect.maxX, y: rect.minY + (rect.height - size.height) / 2,
            width: max(textView.bounds.width - rect.maxX, 0), height: size.height)
        ghost.isHidden = false
    }

    private func toggleHistory() {
        if listMode == .history {
            closeList()
            return
        }
        history.loadIfNeeded()
        listMode = .history
        showHistory(history.list.matches(text))
        list.isHidden = false
        updateGhost()
        onHeightChange?()
    }

    private func refreshHistoryList() {
        historyGeneration += 1
        let generation = historyGeneration
        let query = text
        let entries = history.list
        Self.completionQueue.async { [weak self] in
            let matches = entries.matches(query)
            DispatchQueue.main.async {
                guard let self, self.historyGeneration == generation, self.listMode == .history else { return }
                self.showHistory(matches)
            }
        }
    }

    private func showHistory(_ matches: [String]) {
        historyMatches = matches
        let items = historyMatches.map { command -> SuggestionItem in
            let outcome = history.outcome(of: command)
            let failed: Bool
            if case .failed = outcome { failed = true } else { failed = false }
            return SuggestionItem(
                title: command, detail: failed ? "falló" : "",
                symbol: failed ? "xmark.circle" : "clock.arrow.circlepath", isWarning: failed)
        }
        list.show(
            title: historyMatches.isEmpty ? "HISTORIAL · sin coincidencias" : "HISTORIAL · ↵ usar · esc cerrar",
            items: items, font: font)
        onHeightChange?()
    }

    private func complete() {
        let caret = textView.selectedRange().location
        let snapshot = text
        let token = CommandCompletion.token(in: snapshot, caret: caret)
        let directory = workingDirectory()
        let commands = history.commandNames
        completionGeneration += 1
        let generation = completionGeneration
        Self.completionQueue.async { [weak self] in
            let candidates = CommandCompletion.candidates(
                for: token, workingDirectory: directory, commands: commands)
            DispatchQueue.main.async {
                guard let self, generation == self.completionGeneration, self.isInteractive,
                    self.text == snapshot, self.textView.selectedRange().location == caret
                else { return }
                self.present(candidates, for: token)
            }
        }
    }

    private func present(_ candidates: [CompletionCandidate], for token: CompletionToken) {
        guard !candidates.isEmpty else {
            NSSound.beep()
            return
        }
        if candidates.count == 1 {
            insert(candidates[0].insertion, replacing: token)
            return
        }
        let common = CommandCompletion.commonPrefix(candidates.map(\.insertion))
        let typed = CommandCompletion.escaped(token.text)
        if common.count > typed.count {
            insert(common, replacing: token)
            return
        }
        listMode = .completion(token)
        completionCandidates = candidates
        list.show(
            title: "COMPLETAR · ↵ elegir · esc cerrar",
            items: candidates.map {
                SuggestionItem(
                    title: $0.display, detail: $0.isDirectory ? "carpeta" : "",
                    symbol: $0.isDirectory ? "folder" : (token.isCommandPosition ? "terminal" : "doc"),
                    isWarning: false)
            }, font: font)
        list.isHidden = false
        ghost.isHidden = true
        onHeightChange?()
    }

    private func insert(_ insertion: String, replacing token: CompletionToken) {
        let range = NSRange(location: token.range.lowerBound, length: token.range.count)
        if textView.shouldChangeText(in: range, replacementString: insertion) {
            textView.replaceCharacters(in: range, with: insertion)
            textView.didChangeText()
        }
    }

    private func chooseListItem(_ index: Int) {
        switch listMode {
        case .history:
            guard historyMatches.indices.contains(index) else { return }
            let command = historyMatches[index]
            closeList()
            text = command
        case .completion(let token):
            guard completionCandidates.indices.contains(index) else { return }
            let candidate = completionCandidates[index]
            closeList()
            insert(candidate.insertion, replacing: token)
        case nil:
            break
        }
        focus()
    }

    func closeList() {
        guard listMode != nil else { return }
        listMode = nil
        list.isHidden = true
        completionCandidates = []
        historyMatches = []
        updateGhost()
        onHeightChange?()
    }

    func openHistory() {
        focus()
        if listMode != .history { toggleHistory() }
    }
}
