import AppKit
import TerminalCore

final class SyntaxColorizer {
    static let fullPassDelay: TimeInterval = 0.3
    static let visibleMarginLines = 200

    var language: SyntaxLanguage
    var theme: ViewerTheme
    private weak var storage: NSTextStorage?
    private var generation = 0
    private var colored = IndexSet()
    private var fullPass: DispatchWorkItem?
    private let queue = DispatchQueue(label: "terminal-h.viewers.highlight", qos: .userInitiated)

    init(language: SyntaxLanguage, theme: ViewerTheme, storage: NSTextStorage) {
        self.language = language
        self.theme = theme
        self.storage = storage
    }

    var isLargeDocument: Bool {
        (storage?.length ?? 0) >= FileLoadPlan.fullHighlightLimit
    }

    func documentDidLoad() {
        generation += 1
        colored = IndexSet()
        fullPass?.cancel()
        guard let storage else { return }
        resetColor(NSRange(location: 0, length: storage.length))
        if !isLargeDocument {
            scheduleFullPass(after: 0)
        }
    }

    func textDidChange(in editedRange: NSRange, lineStarts: LineStarts) {
        generation += 1
        guard let storage else { return }
        colored = IndexSet()
        let range = paragraphRange(around: editedRange, lineStarts: lineStarts, length: storage.length)
        highlightSynchronously(range)
        if !isLargeDocument {
            scheduleFullPass(after: Self.fullPassDelay)
        }
    }

    func highlightVisible(_ visible: NSRange, lineStarts: LineStarts) {
        guard isLargeDocument, let storage else { return }
        let firstLine = max(0, lineStarts.line(containing: visible.location) - Self.visibleMarginLines)
        let lastLine = min(
            lineStarts.count - 1, lineStarts.line(containing: NSMaxRange(visible)) + Self.visibleMarginLines)
        let start = lineStarts.starts[firstLine]
        let end = lastLine + 1 < lineStarts.count ? lineStarts.starts[lastLine + 1] : storage.length
        guard end > start, !colored.contains(integersIn: start..<end) else { return }
        highlightSynchronously(NSRange(location: start, length: end - start))
        colored.insert(integersIn: start..<end)
    }

    func restyle(lineStarts: LineStarts, visible: NSRange) {
        if isLargeDocument {
            colored = IndexSet()
            highlightVisible(visible, lineStarts: lineStarts)
        } else {
            scheduleFullPass(after: 0)
        }
    }

    private func scheduleFullPass(after delay: TimeInterval) {
        fullPass?.cancel()
        guard let storage else { return }
        let expectedGeneration = generation
        let text = storage.string
        let length = storage.length
        let language = language
        let work = DispatchWorkItem { [weak self] in
            let tokens = SyntaxHighlighter.tokens(in: text, language: language)
            DispatchQueue.main.async {
                guard let self, self.generation == expectedGeneration, self.storage?.length == length else { return }
                self.apply(tokens, offset: 0, range: NSRange(location: 0, length: length))
            }
        }
        fullPass = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func highlightSynchronously(_ range: NSRange) {
        guard let storage, range.length > 0 else { return }
        let text = (storage.string as NSString).substring(with: range)
        apply(SyntaxHighlighter.tokens(in: text, language: language), offset: range.location, range: range)
    }

    private func resetColor(_ range: NSRange) {
        guard let storage, range.length > 0 else { return }
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: theme.foreground, range: range)
        storage.endEditing()
    }

    private func apply(_ tokens: [SyntaxToken], offset: Int, range: NSRange) {
        guard let storage, NSMaxRange(range) <= storage.length else { return }
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: theme.foreground, range: range)
        let limit = NSMaxRange(range)
        for token in tokens {
            let location = token.range.lowerBound + offset
            let length = min(token.range.count, limit - location)
            guard length > 0 else { continue }
            storage.addAttribute(
                .foregroundColor, value: theme.color(for: token.kind),
                range: NSRange(location: location, length: length))
        }
        storage.endEditing()
    }

    private func paragraphRange(around range: NSRange, lineStarts: LineStarts, length: Int) -> NSRange {
        let startLine = lineStarts.line(containing: min(range.location, length))
        let endLine = lineStarts.line(containing: min(NSMaxRange(range), length))
        let start = lineStarts.starts[startLine]
        let end = endLine + 1 < lineStarts.count ? lineStarts.starts[endLine + 1] : length
        return NSRange(location: start, length: max(0, min(end, length) - start))
    }
}
