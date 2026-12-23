import AppKit
import TerminalCore
import PDFKit

final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let documentFrame = documentView.frame
        if documentFrame.width < rect.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        }
        if documentFrame.height < rect.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        }
        return rect
    }
}

final class CheckerboardView: NSView {
    enum Layout {
        static let square: CGFloat = 8
    }

    var light: NSColor = .white
    var dark: NSColor = .lightGray

    override var isFlipped: Bool { true }

    override func draw(_ rect: NSRect) {
        let dirtyRect = rect.intersection(bounds)
        light.setFill()
        dirtyRect.fill()
        dark.setFill()
        let size = Layout.square
        let firstRow = Int(dirtyRect.minY / size)
        let lastRow = Int(dirtyRect.maxY / size)
        let firstColumn = Int(dirtyRect.minX / size)
        let lastColumn = Int(dirtyRect.maxX / size)
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn where (row + column) % 2 == 1 {
                NSRect(x: CGFloat(column) * size, y: CGFloat(row) * size, width: size, height: size)
                    .intersection(bounds).fill()
            }
        }
    }
}

final class FocusableScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { true }
}

final class ImageViewer: NSObject, ViewerContent {
    enum Layout {
        static let minimumMagnification: CGFloat = 0.02
        static let maximumMagnification: CGFloat = 32
        static let fitMargin: CGFloat = 24
    }

    let view: NSView
    private let scrollView = FocusableScrollView()
    private let board = CheckerboardView()
    private let imageView = NSImageView()
    private var pixelSize: NSSize
    private var userZoomed = false
    private var frameObserver: NSObjectProtocol?

    private weak var host: ViewerHost?

    init(decoded: DecodedImage, theme: ViewerTheme, host: ViewerHost) {
        self.host = host
        pixelSize = decoded.pixelSize
        let image = decoded.image
        view = scrollView
        super.init()
        scrollView.contentView = CenteringClipView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Layout.minimumMagnification
        scrollView.maxMagnification = Layout.maximumMagnification
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.animates = true
        imageView.autoresizingMask = [.width, .height]
        board.addSubview(imageView)
        scrollView.documentView = board
        show(image, keepingZoom: false)
        apply(theme: theme)
        scrollView.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scrollView, queue: .main
        ) { [weak self] _ in
            self?.fitIfNeeded()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(userDidMagnify), name: NSScrollView.didEndLiveMagnifyNotification,
            object: scrollView)
    }

    deinit {
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
        NotificationCenter.default.removeObserver(self)
    }

    var kindDescription: String {
        ViewerCopy.imageDescription(width: Int(pixelSize.width), height: Int(pixelSize.height))
    }

    var focusView: NSView? { scrollView }

    var zoomMode: ViewerZoomMode { .fitted }

    var zoomScale: CGFloat { scrollView.magnification }

    func zoom(_ step: ViewerZoomStep) {
        switch step {
        case .reset:
            userZoomed = false
            fitIfNeeded()
            return
        case .scale(let scale):
            setMagnification(scale)
        case .zoomIn:
            setMagnification(scrollView.magnification * ViewerZoom.factor)
        case .zoomOut:
            setMagnification(scrollView.magnification / ViewerZoom.factor)
        }
        userZoomed = true
    }

    private func setMagnification(_ value: CGFloat) {
        let clamped = min(max(value, Layout.minimumMagnification), Layout.maximumMagnification)
        let visible = scrollView.documentVisibleRect
        scrollView.setMagnification(clamped, centeredAt: NSPoint(x: visible.midX, y: visible.midY))
        host?.zoomDidChange()
    }

    func reloadTask(from url: URL) -> ViewerReload {
        { [weak self] in
            guard let decoded = Self.decode(url) else { throw ViewerError(message: ViewerCopy.imageErrorDetail) }
            return {
                guard let self else { return }
                let sameSize = decoded.pixelSize == self.pixelSize
                self.pixelSize = decoded.pixelSize
                self.show(decoded.image, keepingZoom: sameSize)
            }
        }
    }

    static func decode(_ url: URL) -> DecodedImage? {
        if let decoded = ImageDecoder.decode(url, maximumPixelSize: ImageDecoder.viewerMaximumPixelSize) {
            return decoded
        }
        guard let image = NSImage(contentsOf: url), image.isValid else { return nil }
        return DecodedImage(image: image, pixelSize: pixelSize(of: image))
    }

    func apply(theme: ViewerTheme) {
        scrollView.backgroundColor = theme.chrome
        board.light = theme.palette.isLight ? .white : NSColor(white: 0.22, alpha: 1)
        board.dark = theme.palette.isLight ? NSColor(white: 0.9, alpha: 1) : NSColor(white: 0.17, alpha: 1)
        board.needsDisplay = true
    }

    private func show(_ image: NSImage, keepingZoom: Bool) {
        let size = image.size.width > 0 && image.size.height > 0 ? image.size : pixelSize
        imageView.image = image
        board.frame = NSRect(origin: .zero, size: size)
        imageView.frame = board.bounds
        if !keepingZoom { userZoomed = false }
        fitIfNeeded()
    }

    @objc private func userDidMagnify() {
        userZoomed = true
        host?.zoomDidChange()
    }

    private func fitIfNeeded() {
        guard !userZoomed else { return }
        let available = scrollView.contentSize
        let size = board.frame.size
        guard size.width > 0, size.height > 0, available.width > 0, available.height > 0 else { return }
        let fit = min(
            (available.width - Layout.fitMargin) / size.width, (available.height - Layout.fitMargin) / size.height)
        scrollView.magnification = max(Layout.minimumMagnification, min(1, fit))
        host?.zoomDidChange()
    }

    static func pixelSize(of image: NSImage) -> NSSize {
        let widest = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        if let widest, widest.pixelsWide > 0, widest.pixelsHigh > 0 {
            return NSSize(width: widest.pixelsWide, height: widest.pixelsHigh)
        }
        return image.size
    }
}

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
        switch step {
        case .reset: pdfView.autoScales = true
        case .scale(let scale): setScale(scale)
        case .zoomIn: setScale(pdfView.scaleFactor * ViewerZoom.factor)
        case .zoomOut: setScale(pdfView.scaleFactor / ViewerZoom.factor)
        }
    }

    private func setScale(_ scale: CGFloat) {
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

final class MessageViewer: NSObject, ViewerContent {
    enum Layout {
        static let iconSize: CGFloat = 64
        static let spacing: CGFloat = 10
        static let titleSize: CGFloat = 15
        static let detailSize: CGFloat = 12
        static let maximumWidth: CGFloat = 420
    }

    let view = NSView()
    let kindDescription: String
    private let url: URL
    private let revealsInstead: Bool
    private let titleLabel: NSTextField
    private let detailLabel: NSTextField

    init(url: URL, title: String, detail: String, kindDescription: String, theme: ViewerTheme) {
        self.url = url
        self.kindDescription = kindDescription
        revealsInstead = LaunchSafety.mustRevealInsteadOfOpening(url)
        titleLabel = NSTextField(labelWithString: title)
        detailLabel = NSTextField(wrappingLabelWithString: detail)
        super.init()
        view.wantsLayer = true
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: url.path))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: Layout.iconSize).isActive = true
        icon.heightAnchor.constraint(equalToConstant: Layout.iconSize).isActive = true
        titleLabel.font = .systemFont(ofSize: Layout.titleSize, weight: .semibold)
        titleLabel.alignment = .center
        detailLabel.font = .systemFont(ofSize: Layout.detailSize)
        detailLabel.alignment = .center
        detailLabel.preferredMaxLayoutWidth = Layout.maximumWidth
        let buttonTitle = revealsInstead ? ViewerCopy.revealInFinder : ViewerCopy.openWithDefaultApp
        let button = NSButton(title: buttonTitle, target: self, action: #selector(openExternally))
        button.bezelStyle = .push
        let stack = NSStackView(views: [icon, titleLabel, detailLabel, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = Layout.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.maximumWidth),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: Layout.spacing),
        ])
        apply(theme: theme)
    }

    var focusView: NSView? { nil }

    func reloadTask(from url: URL) -> ViewerReload {
        { {} }
    }

    func apply(theme: ViewerTheme) {
        view.layer?.backgroundColor = theme.background.cgColor
        titleLabel.textColor = theme.foreground
        detailLabel.textColor = theme.muted
    }

    @objc private func openExternally() {
        if revealsInstead || LaunchSafety.mustRevealInsteadOfOpening(url) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}
