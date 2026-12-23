import AppKit
import TerminalCore

final class CommandInputView: NSView, NSTextViewDelegate {
    private enum Layout {
        static let horizontalInset: CGFloat = 18
        static let verticalInset: CGFloat = 11
        static let maximumLines: CGFloat = 8
        static let contextSpacing: CGFloat = 6
        static let inactiveAlpha: CGFloat = 0.55
    }

    private static let placeholderText =
        "Escribe un comando   ⇧↵ nueva línea · ⌃R historial · ⇥ completar · → aceptar sugerencia"

    var onSubmit: ((String) -> Void)?
    var onSendControl: ((UInt8) -> Void)?
    var onHeightChange: (() -> Void)?
    var onCopyWithoutSelection: (() -> Void)?
    var workingDirectory: () -> String? = { nil }

    var list: SuggestionListView { suggestions.list }
    private let suggestions: CommandSuggestions
    private let history: CommandHistory
    private let textView = CommandTextView()
    private let textScroll = NSScrollView()
    private let promptGlyph = NSTextField(labelWithString: "❯")
    private let contextLabel = PromptContextLabel()
    private let ghost = NSTextField(labelWithString: "")
    private let placeholder = NSTextField(labelWithString: CommandInputView.placeholderText)
    private var font: NSFont
    private var historyIndex: Int?
    private var historyPrefix = ""
    private var applyingHighlight = false

    init(history: CommandHistory, font: NSFont) {
        self.history = history
        self.font = font
        suggestions = CommandSuggestions(history: history, font: font)
        super.init(frame: .zero)
        wantsLayer = true
        configureTextView()
        promptGlyph.font = .systemFont(ofSize: font.pointSize, weight: .bold)
        for label in [ghost, placeholder] {
            label.isSelectable = false
            label.lineBreakMode = .byClipping
        }
        addSubview(contextLabel)
        addSubview(promptGlyph)
        addSubview(textScroll)
        textView.addSubview(ghost)
        textView.addSubview(placeholder)
        connectSuggestions()
        applyTheme()
        applyFont(font)
    }

    required init?(coder: NSCoder) { nil }

    var text: String {
        get { textView.string }
        set {
            if !textView.replace(textView.wholeRange, with: newValue) {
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
        guard textView.replace(selection, with: value) else { return }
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
                suggestions.cancelCompletion()
                suggestions.close()
            }
        }
    }

    func setContext(_ runs: [PromptRun]) {
        guard contextLabel.show(runs) else { return }
        needsLayout = true
        onHeightChange?()
    }

    private var lineHeight: CGFloat { font.lineHeight + 2 }

    private var contextHeight: CGFloat {
        contextLabel.isHidden ? 0 : contextLabel.lineHeight + Layout.contextSpacing
    }

    var preferredHeight: CGFloat {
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
        suggestions.font = newFont
        textView.font = newFont
        ghost.font = newFont
        placeholder.font = .systemFont(ofSize: max(newFont.pointSize - 1, 12))
        promptGlyph.font = .systemFont(ofSize: newFont.pointSize, weight: .heavy)
        contextLabel.apply(baseFont: newFont)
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
        contextLabel.render()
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
        textView.disableSubstitutions()
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.growVertically()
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
        guard event.shortcutModifiers == .control, let key = event.charactersIgnoringModifiers?.lowercased() else {
            return false
        }
        switch key {
        case "r":
            suggestions.toggleHistory(matching: text)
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
            if suggestions.hasSelection {
                suggestions.chooseSelected()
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
            if suggestions.isOpen {
                suggestions.close()
            } else if !ghost.isHidden {
                ghost.isHidden = true
            } else {
                clear()
            }
            return true
        case #selector(moveUp(_:)):
            if suggestions.isOpen {
                list.moveSelection(by: -1)
                return true
            }
            guard self.textView.isOnFirstLine else { return false }
            stepHistory(older: true)
            return true
        case #selector(moveDown(_:)):
            if suggestions.isOpen {
                list.moveSelection(by: 1)
                return true
            }
            guard self.textView.isOnLastLine, historyIndex != nil else { return false }
            stepHistory(older: false)
            return true
        case #selector(moveRight(_:)), #selector(moveToEndOfLine(_:)), #selector(moveToEndOfParagraph(_:)):
            guard self.textView.isCaretAtEnd, let suggestion = currentSuggestion else { return false }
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
        suggestions.textDidChange(to: text)
        updateGhost()
        onHeightChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) { updateGhost() }

    private var currentSuggestion: String? {
        guard !text.isEmpty else { return nil }
        return history.list.suggestion(for: text)
    }

    private func submit() {
        guard isInteractive else { return }
        let command = text
        suggestions.close()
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
        suggestions.close()
        guard !text.isEmpty, textView.replace(textView.wholeRange, with: "") else { return }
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
        let painter = CommandPainter(font: font, isKnownCommand: history.isKnownCommand)
        painter.paint(storage)
        textView.typingAttributes = painter.baseAttributes
    }

    private func updateGhost() {
        placeholder.isHidden = !text.isEmpty
        if !placeholder.isHidden {
            let size = placeholder.intrinsicContentSize
            placeholder.frame = NSRect(
                x: 0, y: (lineHeight - size.height) / 2, width: max(textView.bounds.width, 0), height: size.height)
        }
        guard textView.isCaretAtEnd, !suggestions.isOpen, let suggestion = currentSuggestion,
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

    private func complete() {
        let caret = textView.selectedRange().location
        let snapshot = text
        let request = CommandSuggestions.Request(text: snapshot, caret: caret, workingDirectory: workingDirectory())
        suggestions.complete(request) { [weak self] in
            guard let self, self.isInteractive else { return false }
            return self.text == snapshot && self.textView.selectedRange().location == caret
        }
    }

    private func connectSuggestions() {
        suggestions.onChange = { [weak self] in
            self?.updateGhost()
            self?.onHeightChange?()
        }
        suggestions.onUseCommand = { [weak self] command in self?.text = command }
        suggestions.onInsert = { [weak self] insertion, token in
            self?.textView.replace(
                NSRange(location: token.range.lowerBound, length: token.range.count), with: insertion)
        }
        suggestions.onChosen = { [weak self] in self?.focus() }
    }

    func closeList() { suggestions.close() }

    func openHistory() {
        focus()
        if !suggestions.isShowingHistory { suggestions.toggleHistory(matching: text) }
    }
}
