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
    private var applied: SyntaxRuns?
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
        applied = nil
        guard let storage else { return }
        resetColor(NSRange(location: 0, length: storage.length))
        if !isLargeDocument {
            applied = SyntaxRuns(length: storage.length)
            scheduleFullPass(after: 0)
        }
    }

    func textDidChange(in editedRange: NSRange, changeInLength delta: Int?, lineStarts: LineStarts) {
        generation += 1
        guard let storage else { return }
        colored = IndexSet()
        let range = paragraphRange(around: editedRange, lineStarts: lineStarts, length: storage.length)
        let painted = continuationPaint(range) ?? highlightSynchronously(range)
        guard !isLargeDocument else {
            applied = nil
            return
        }
        if var runs = applied, let delta, let painted, runs.length + delta == storage.length,
            range.length - delta >= 0
        {
            runs.splice(replacingOld: range.location..<(NSMaxRange(range) - delta), with: painted)
            applied = runs.length == storage.length ? runs : nil
        } else {
            applied = nil
        }
        scheduleFullPass(after: Self.fullPassDelay)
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
        applied = nil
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
        let previous = applied
        let work = DispatchWorkItem { [weak self] in
            let fresh = SyntaxRuns(tokens: SyntaxHighlighter.tokens(in: text, language: language), length: length)
            let changes = previous.map { SyntaxRuns.differences(from: $0, to: fresh) } ?? fresh.runs
            DispatchQueue.main.async {
                guard let self, self.generation == expectedGeneration, self.storage?.length == length else { return }
                self.paint(changes)
                self.applied = fresh
            }
        }
        fullPass = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func continuationPaint(_ range: NSRange) -> SyntaxRuns? {
        guard !isLargeDocument, range.location > 0, range.length > 0,
            let run = applied?.run(containing: range.location - 1), run.end > range.location,
            let kind = run.kind, kind == .comment || kind == .string
        else { return nil }
        let tokens = [SyntaxToken(kind: kind, range: 0..<range.length)]
        apply(tokens, offset: range.location, range: range)
        return SyntaxRuns(tokens: tokens, length: range.length)
    }

    @discardableResult
    private func highlightSynchronously(_ range: NSRange) -> SyntaxRuns? {
        guard let storage, range.length > 0 else { return range.length == 0 ? SyntaxRuns(length: 0) : nil }
        let text = (storage.string as NSString).substring(with: range)
        let tokens = SyntaxHighlighter.tokens(in: text, language: language)
        apply(tokens, offset: range.location, range: range)
        return SyntaxRuns(tokens: tokens, length: range.length)
    }

    private func paint(_ changes: [SyntaxRuns.Run]) {
        guard let storage, !changes.isEmpty else { return }
        let length = storage.length
        storage.beginEditing()
        for change in changes where change.end <= length && change.end > change.start {
            let color = change.kind.map { theme.color(for: $0) } ?? theme.foreground
            storage.addAttribute(
                .foregroundColor, value: color,
                range: NSRange(location: change.start, length: change.end - change.start))
        }
        storage.endEditing()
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
