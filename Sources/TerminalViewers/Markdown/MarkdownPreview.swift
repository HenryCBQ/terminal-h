import AppKit
import InterfaceKit
import TerminalCore

final class MarkdownPreview: NSObject, NSTextViewDelegate {
    private static let anchorMargin: CGFloat = 12
    private static let queue = DispatchQueue(label: "terminal-h.viewers.markdown", qos: .userInitiated)

    let scrollView = NSScrollView()
    let textView = MarkdownTextView(frame: .zero)
    var onOpenLink: ((URL) -> Void)?

    private(set) var needsRender = true
    var isRendering: Bool { renderingRevision != nil }
    private let documentURL: URL?
    private var theme: ViewerTheme
    private var revision = 0
    private var renderingRevision: Int?
    private var completions: [() -> Void] = []
    private var frameObserver: NSObjectProtocol?

    init(theme: ViewerTheme, documentURL: URL?) {
        self.theme = theme
        self.documentURL = documentURL
        super.init()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        configureTextView()
        scrollView.documentView = textView
        followWidth()
        apply(theme: theme)
    }

    deinit {
        frameObserver.map(NotificationCenter.default.removeObserver)
    }

    func apply(theme: ViewerTheme) {
        self.theme = theme
        textView.metrics = MarkdownStyle(theme: theme)
        textView.backgroundColor = theme.background
        scrollView.backgroundColor = theme.background
        textView.codeBackground = theme.subtleFill
        textView.quoteBar = theme.divider.blended(withFraction: 0.4, of: theme.muted) ?? theme.muted
        textView.ruleColor = theme.divider
        textView.selectedTextAttributes = [.backgroundColor: theme.selection]
        textView.linkTextAttributes = [
            .foregroundColor: theme.accent, .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        invalidate()
    }

    func invalidate() {
        needsRender = true
        revision += 1
    }

    func render(_ text: String, then completion: (() -> Void)? = nil) {
        if let completion { completions.append(completion) }
        guard renderingRevision != revision else { return }
        let rendering = revision
        renderingRevision = rendering
        let renderer = MarkdownRenderer(style: MarkdownStyle(theme: theme), documentURL: documentURL)
        Self.queue.async { [weak self] in
            let rendered = renderer.render(text)
            DispatchQueue.main.async {
                guard let self, self.revision == rendering else { return }
                self.show(rendered)
            }
        }
    }

    private func show(_ rendered: NSAttributedString) {
        let position = textView.readingPosition
        textView.textStorage?.setAttributedString(rendered)
        textView.restore(position)
        needsRender = false
        renderingRevision = nil
        let finished = completions
        completions = []
        finished.forEach { $0() }
    }

    func scroll(toAnchor anchor: String) {
        scroll(to: textView.textStorage.flatMap { MarkdownRenderer.anchorLocation(anchor, in: $0) })
    }

    func scroll(toHeading index: Int) {
        var locations: [Int] = []
        if let storage = textView.textStorage {
            storage.enumerateAttribute(.markdownAnchor, in: NSRange(location: 0, length: storage.length)) {
                value, range, _ in
                if value is String { locations.append(range.location) }
            }
        }
        scroll(to: locations.indices.contains(index) ? locations[index] : nil)
    }

    private func scroll(to location: Int?) {
        guard let location else {
            NSSound.beep()
            return
        }
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let glyphs = layout.glyphRange(
            forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        layout.ensureLayout(forGlyphRange: NSRange(location: 0, length: NSMaxRange(glyphs)))
        let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let top = max(0, rect.minY + textView.textContainerOrigin.y - Self.anchorMargin)
        textView.scroll(NSPoint(x: 0, y: top))
        textView.setSelectedRange(NSRange(location: location, length: 0))
    }

    private func configureTextView() {
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.growVertically()
        textView.textContainer?.lineFragmentPadding = 0
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.delegate = self
    }

    private func followWidth() {
        scrollView.contentView.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let width = self.scrollView.contentView.bounds.width
                guard self.textView.frame.width != width else { return }
                self.textView.setFrameSize(NSSize(width: width, height: self.textView.frame.height))
            }
        }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) {
            onOpenLink?(url)
        } else {
            NSSound.beep()
        }
        return true
    }
}
