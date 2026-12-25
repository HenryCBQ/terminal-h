import AppKit
import TerminalCore

public final class SelectionHighlight {
    public var palette: ThemePalette? {
        didSet { apply() }
    }
    private weak var textView: NSTextView?
    private let blink = CopyBlink()

    public init(_ textView: NSTextView) {
        self.textView = textView
        blink.onChange = { [weak self] in self?.apply() }
    }

    public func blinkCopied() {
        blink.start()
    }

    private func apply() {
        guard let palette, let textView else { return }
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor(blink.isLit ? palette.accent : palette.textSelection),
            .foregroundColor: NSColor(blink.isLit ? palette.background : palette.foreground),
        ]
        textView.needsDisplay = true
    }
}
