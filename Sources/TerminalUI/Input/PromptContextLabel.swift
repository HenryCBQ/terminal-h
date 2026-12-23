import AppKit
import InterfaceKit
import TerminalCore

final class PromptContextLabel: NSTextField {
    private enum Layout {
        static let sizeDelta: CGFloat = 1.5
        static let minimumSize: CGFloat = 11
        static let dimAlpha: CGFloat = 0.6
    }

    private var runs: [PromptRun] = []
    private var regular = NSFont.monospacedSystemFont(ofSize: Layout.minimumSize, weight: .regular)

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        lineBreakMode = .byTruncatingTail
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    var lineHeight: CGFloat { runs.isEmpty ? 0 : regular.lineHeight }

    func show(_ newRuns: [PromptRun]) -> Bool {
        guard newRuns != runs else { return false }
        runs = newRuns
        render()
        return true
    }

    func apply(baseFont: NSFont) {
        let size = max(baseFont.pointSize - Layout.sizeDelta, Layout.minimumSize)
        regular =
            NSFont(descriptor: baseFont.fontDescriptor, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        render()
    }

    func render() {
        isHidden = runs.isEmpty
        let bold = regular.bold
        let text = NSMutableAttributedString()
        for run in runs {
            let color = run.color.map(AppTheme.color(for:)) ?? AppTheme.muted
            text.append(
                NSAttributedString(
                    string: run.text,
                    attributes: [
                        .font: run.bold ? bold : regular,
                        .foregroundColor: run.dim ? color.withAlphaComponent(Layout.dimAlpha) : color,
                    ]))
        }
        attributedStringValue = text
    }
}
