import AppKit
import PDFKit
import TerminalCore

final class PDFViewer: NSObject, ViewerContent, PDFViewDelegate, NSSearchFieldDelegate {
    enum Layout {
        static let searchWidth: CGFloat = 190
        static let minimumScale: CGFloat = 0.1
        static let maximumScale: CGFloat = 16
    }

    let view: NSView
    private let pdfView = PDFView()
    private let pageLabel = ViewerControls.label()
    private let matchLabel = ViewerControls.label()
    private let searchField = NSSearchField()
    private var matches: [PDFSelection] = []
    private var matchIndex = 0
    private var searchedText = ""

    private weak var host: ViewerHost?

    init?(url: URL, theme: ViewerTheme, host: ViewerHost) {
        guard let document = PDFDocument(url: url) else { return nil }
        self.host = host
        view = pdfView
        super.init()
        pdfView.minScaleFactor = Layout.minimumScale
        pdfView.maxScaleFactor = Layout.maximumScale
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.document = document
        pdfView.delegate = self
        searchField.placeholderString = ViewerCopy.pdfSearchPlaceholder
        searchField.controlSize = ViewerControls.controlSize
        searchField.font = .systemFont(ofSize: ViewerControls.fontSize)
        searchField.sendsSearchStringImmediately = false
        searchField.sendsWholeSearchString = true
        searchField.target = self
        searchField.action = #selector(searchSubmitted)
        searchField.delegate = self
        searchField.widthAnchor.constraint(equalToConstant: Layout.searchWidth).isActive = true
        matchLabel.isHidden = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: pdfView)
        apply(theme: theme)
        updatePageLabel()
    }

    @objc private func scaleChanged() { host?.zoomDidChange() }

    var zoomMode: ViewerZoomMode { .fitted }

    var zoomScale: CGFloat { pdfView.scaleFactor }

    func zoom(_ step: ViewerZoomStep) {
        guard let scale = ViewerZoom.fittedScale(after: step, from: pdfView.scaleFactor) else {
            pdfView.autoScales = true
            return
        }
        pdfView.autoScales = false
        pdfView.scaleFactor = min(max(scale, Layout.minimumScale), Layout.maximumScale)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        if case .web(let target) = MarkdownLink.target(of: url, document: nil) {
            NSWorkspace.shared.open(target)
        } else {
            NSSound.beep()
        }
    }

    var kindDescription: String {
        ViewerCopy.pdfDescription(pages: pdfView.document?.pageCount ?? 0)
    }

    var focusView: NSView? { pdfView }

    var accessoryViews: [NSView] { [pageLabel, matchLabel, searchField] }

    func performFind(_ action: NSTextFinder.Action) -> Bool {
        switch action {
        case .showFindInterface:
            view.window?.makeFirstResponder(searchField)
        case .nextMatch:
            step(by: 1)
        case .previousMatch:
            step(by: -1)
        default:
            return false
        }
        return true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        searchField.stringValue = ""
        search("")
        view.window?.makeFirstResponder(pdfView)
        return true
    }

    @objc private func searchSubmitted() {
        let text = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == searchedText, !matches.isEmpty {
            step(by: 1)
        } else {
            search(text)
        }
    }

    private func search(_ text: String) {
        searchedText = text
        matches = text.isEmpty ? [] : pdfView.document?.findString(text, withOptions: [.caseInsensitive]) ?? []
        matchIndex = 0
        pdfView.highlightedSelections = matches.isEmpty ? nil : matches
        matchLabel.isHidden = text.isEmpty
        showMatch()
    }

    private func step(by offset: Int) {
        guard !matches.isEmpty else {
            NSSound.beep()
            return
        }
        matchIndex = (matchIndex + offset + matches.count) % matches.count
        showMatch()
    }

    private func showMatch() {
        matchLabel.stringValue = ViewerCopy.pdfMatches(matches.isEmpty ? 0 : matchIndex + 1, of: matches.count)
        guard matches.indices.contains(matchIndex) else {
            pdfView.clearSelection()
            return
        }
        let selection = matches[matchIndex]
        pdfView.setCurrentSelection(selection, animate: true)
        pdfView.go(to: selection)
    }

    @objc private func pageChanged() {
        updatePageLabel()
    }

    private func updatePageLabel() {
        guard let document = pdfView.document, let page = pdfView.currentPage else {
            pageLabel.stringValue = ""
            return
        }
        pageLabel.stringValue = ViewerCopy.pdfPage(document.index(for: page) + 1, of: document.pageCount)
    }

    func reloadTask(from url: URL) -> ViewerReload {
        { [weak self] in
            guard let document = PDFDocument(url: url) else { throw ViewerError(message: ViewerCopy.pdfErrorDetail) }
            return { self?.show(document) }
        }
    }

    private func show(_ document: PDFDocument) {
        let page = pdfView.currentPage.flatMap { pdfView.document?.index(for: $0) }
        pdfView.document = document
        if let page, let target = document.page(at: min(page, document.pageCount - 1)) {
            pdfView.go(to: target)
        }
        search(searchedText)
        updatePageLabel()
    }

    func apply(theme: ViewerTheme) {
        pdfView.backgroundColor = theme.chrome
    }
}
