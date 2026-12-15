import AppKit
import TerminalCore

final class CodeEditor: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
    enum Layout {
        static let textInset = NSSize(width: 8, height: 10)
        static let tabWidth = 4
        static let flashDuration: TimeInterval = 1.2
        static let flashAlpha: CGFloat = 0.28
        static let markAlpha: CGFloat = 0.22
        static let visibleHighlightDelay: TimeInterval = 0.05
        static let followEndTolerance: CGFloat = 4
        static let lineFieldSize = NSSize(width: 220, height: 24)
    }

    static let wrapsLinesKey = "ViewerWrapsLines"
    static let wrapsLinesDidChange = Notification.Name("terminal-h.viewer.wrapsLinesDidChange")

    let scrollView = NSScrollView()
    let textView: CodeTextView
    private let ruler: LineNumberRuler
    private let colorizer: SyntaxColorizer
    private let undo = UndoManager()
    private(set) var lineStarts = LineStarts()
    private var theme: ViewerTheme
    private var isLoading = false
    private var pendingEdit: NSRange?
    private var pendingDelta: Int?
    private var visibleHighlight: DispatchWorkItem?
    var onTextChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    private let defaults: UserDefaults
    private(set) var wrapsLines: Bool

    init(language: SyntaxLanguage, theme: ViewerTheme, isEditable: Bool, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        wrapsLines = defaults.object(forKey: Self.wrapsLinesKey) as? Bool ?? true
        self.theme = theme
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(
            size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        textView = CodeTextView(frame: .zero, textContainer: container)
        ruler = LineNumberRuler(textView: textView, scrollView: scrollView)
        colorizer = SyntaxColorizer(language: language, theme: theme, storage: storage)
        super.init()
        configureTextView(isEditable: isEditable)
        configureScrollView()
        applyWrapping()
        textView.onToggleWrap = { [weak self] in self?.toggleWrapping() }
        textView.onGoToLine = { [weak self] in self?.promptForLine() }
        textView.lineCommentPrefix = language.lineCommentPrefix
        textView.pairsQuotes = language.pairsQuotes
        NotificationCenter.default.addObserver(
            self, selector: #selector(wrappingPreferenceDidChange(_:)), name: Self.wrapsLinesDidChange, object: nil)
        storage.delegate = self
        ruler.lineStarts = { [weak self] in self?.lineStarts ?? LineStarts() }
        apply(theme: theme)
    }

    var text: String { textView.string }

    var isEditable: Bool {
        get { textView.isEditable }
        set { textView.isEditable = newValue }
    }

    var language: SyntaxLanguage {
        get { colorizer.language }
        set {
            colorizer.language = newValue
            colorizer.documentDidLoad()
            textView.lineCommentPrefix = newValue.lineCommentPrefix
            textView.pairsQuotes = newValue.pairsQuotes
        }
    }

    var caret: (line: Int, column: Int) {
        let location = textView.selectedRange().location
        let line = lineStarts.line(containing: location)
        return (line + 1, location - lineStarts.starts[line] + 1)
    }

    func setText(_ text: String, preservingScroll: Bool) {
        guard let storage = textView.textStorage else { return }
        let origin = scrollView.contentView.bounds.origin
        let selection = textView.selectedRange()
        let followsEnd = preservingScroll && isScrolledToEnd
        isLoading = true
        storage.beginEditing()
        storage.setAttributedString(NSAttributedString(string: text, attributes: baseAttributes()))
        storage.endEditing()
        isLoading = false
        lineStarts = LineStarts(storage.string as NSString)
        textView.indentStyle = IndentStyle.detect(in: storage.string as NSString)
        ruler.updateThickness(lineCount: lineStarts.count)
        undo.removeAllActions()
        textView.markedLine = nil
        colorizer.documentDidLoad()
        if preservingScroll {
            let location = min(selection.location, storage.length)
            textView.setSelectedRange(NSRange(location: location, length: 0))
            if followsEnd {
                textView.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: storage.length, length: 0))
                textView.scrollToEndOfDocument(nil)
            } else {
                scrollView.contentView.scroll(to: origin)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        } else {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            scrollView.contentView.scroll(to: .zero)
        }
        highlightVisibleSoon()
        ruler.needsDisplay = true
    }

    private var isScrolledToEnd: Bool {
        let visible = scrollView.contentView.bounds
        let height = textView.frame.height
        return height > visible.height && visible.maxY >= height - Layout.followEndTolerance
    }

    func replaceAll(with text: String, actionName: String) {
        guard let storage = textView.textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        guard textView.shouldChangeText(in: range, replacementString: text) else { return }
        storage.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: baseAttributes()))
        textView.didChangeText()
        undo.setActionName(actionName)
    }

    func replace(_ range: NSRange, with text: String, actionName: String) {
        guard let storage = textView.textStorage, range.upperBound <= storage.length,
            textView.shouldChangeText(in: range, replacementString: text)
        else { return }
        storage.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: baseAttributes()))
        textView.didChangeText()
        undo.setActionName(actionName)
    }

    func apply(theme: ViewerTheme) {
        self.theme = theme
        colorizer.theme = theme
        textView.font = theme.font
        textView.backgroundColor = theme.background
        textView.insertionPointColor = theme.accent
        textView.currentLineColor = theme.currentLine
        textView.selectedTextAttributes = [.backgroundColor: theme.selection]
        textView.typingAttributes = baseAttributes()
        textView.defaultParagraphStyle = paragraphStyle()
        scrollView.backgroundColor = theme.background
        if let storage = textView.textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.addAttributes(
                [.font: theme.font, .paragraphStyle: paragraphStyle()],
                range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        ruler.apply(theme: theme)
        colorizer.restyle(lineStarts: lineStarts, visible: visibleCharacterRange())
    }

    func markLine(_ line: Int?, color: NSColor?) {
        guard let line, let color, let range = lineStarts.range(ofLine: line - 1) else {
            textView.markedLine = nil
            return
        }
        textView.markedLine = CodeTextView.LineMark(range: range, color: color.withAlphaComponent(Layout.markAlpha))
    }

    func reveal(line: Int?) {
        guard let line, let range = lineStarts.range(ofLine: max(0, line - 1)) else { return }
        textView.setSelectedRange(NSRange(location: range.location, length: 0))
        if let rect = textView.lineRect(for: range) {
            let visibleHeight = scrollView.contentView.bounds.height
            let y = max(0, rect.midY - visibleHeight / 2)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        let mark = CodeTextView.LineMark(range: range, color: theme.accent.withAlphaComponent(Layout.flashAlpha))
        textView.flash = mark
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.flashDuration) { [weak self] in
            guard let self, self.textView.flash?.range == mark.range else { return }
            self.textView.flash = nil
        }
        highlightVisibleSoon()
    }

    func promptForLine() {
        guard let window = textView.window else { return }
        let alert = NSAlert()
        alert.messageText = ViewerCopy.goToLine
        alert.informativeText = ViewerCopy.goToLineHint(lineCount: lineStarts.displayLineCount)
        let field = NSTextField(frame: NSRect(origin: .zero, size: Layout.lineFieldSize))
        field.stringValue = String(caret.line)
        alert.accessoryView = field
        alert.addButton(withTitle: ViewerCopy.go)
        alert.addButton(withTitle: ViewerCopy.cancel)
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let parts = field.stringValue.split(whereSeparator: { $0 == ":" || $0 == "," || $0 == " " })
            guard let line = parts.first.flatMap({ Int($0) }) else {
                NSSound.beep()
                return
            }
            self.reveal(line: min(max(line, 1), self.lineStarts.displayLineCount))
            if let column = parts.dropFirst().first.flatMap({ Int($0) }) { self.moveCaret(toColumn: column) }
            window.makeFirstResponder(self.textView)
        }
    }

    private func moveCaret(toColumn column: Int) {
        let text = textView.string as NSString
        let start = textView.selectedRange().location
        let end = MultiCursor.lineEnd(of: start, in: text)
        textView.setSelectedRange(NSRange(location: min(start + max(column - 1, 0), end), length: 0))
    }

    func toggleWrapping() {
        wrapsLines.toggle()
        defaults.set(wrapsLines, forKey: Self.wrapsLinesKey)
        applyWrapping()
        NotificationCenter.default.post(name: Self.wrapsLinesDidChange, object: self)
    }

    @objc private func wrappingPreferenceDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? !== self else { return }
        let stored = defaults.object(forKey: Self.wrapsLinesKey) as? Bool ?? true
        guard stored != wrapsLines else { return }
        wrapsLines = stored
        applyWrapping()
    }

    private func applyWrapping() {
        guard let container = textView.textContainer else { return }
        let unlimited = CGFloat.greatestFiniteMagnitude
        if wrapsLines {
            scrollView.hasHorizontalScroller = false
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            container.widthTracksTextView = true
            let width = scrollView.contentSize.width
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
            container.containerSize = NSSize(
                width: max(width - 2 * textView.textContainerInset.width, 0), height: unlimited)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: scrollView.contentView.bounds.origin.y))
        } else {
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: unlimited, height: unlimited)
            textView.isHorizontallyResizable = true
            textView.autoresizingMask = [.width, .height]
            scrollView.hasHorizontalScroller = true
        }
        textView.needsDisplay = true
        ruler.needsDisplay = true
        highlightVisibleSoon()
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        undo
    }

    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard !isLoading, editedMask.contains(.editedCharacters) else { return }
        lineStarts.update(editedRange: editedRange, changeInLength: delta, in: textStorage.string as NSString)
        pendingDelta = pendingEdit == nil ? delta : nil
        pendingEdit = pendingEdit.map { NSUnionRange($0, editedRange) } ?? editedRange
    }

    func textDidChange(_ notification: Notification) {
        if let edit = pendingEdit {
            let delta = pendingDelta
            pendingEdit = nil
            pendingDelta = nil
            colorizer.textDidChange(in: edit, changeInLength: delta, lineStarts: lineStarts)
        }
        ruler.updateThickness(lineCount: lineStarts.count)
        ruler.needsDisplay = true
        onTextChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        textView.refreshCurrentLine()
        ruler.needsDisplay = true
        onSelectionChange?()
    }

    private func configureTextView(isEditable: Bool) {
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.textContainerInset = Layout.textInset
        textView.delegate = self
    }

    private func configureScrollView() {
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.documentView = textView
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewDidScroll(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
    }

    @objc private func clipViewDidScroll(_ notification: Notification) {
        ruler.needsDisplay = true
        highlightVisibleSoon()
    }

    private func highlightVisibleSoon() {
        guard colorizer.isLargeDocument else { return }
        visibleHighlight?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.colorizer.highlightVisible(self.visibleCharacterRange(), lineStarts: self.lineStarts)
        }
        visibleHighlight = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.visibleHighlightDelay, execute: work)
    }

    private func visibleCharacterRange() -> NSRange {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else {
            return NSRange(location: 0, length: 0)
        }
        let glyphs = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    private func paragraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: theme.font]).width
        style.tabStops = []
        style.defaultTabInterval = spaceWidth * CGFloat(Layout.tabWidth)
        return style
    }

    private func baseAttributes() -> [NSAttributedString.Key: Any] {
        [.font: theme.font, .foregroundColor: theme.foreground, .paragraphStyle: paragraphStyle()]
    }
}
