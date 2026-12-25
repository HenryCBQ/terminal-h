import AppKit
import InterfaceKit

final class CommandTextView: NSTextView {
    var keyHandler: ((NSEvent) -> Bool)?
    var copyWithoutSelection: (() -> Void)?
    private(set) lazy var selectionHighlight = SelectionHighlight(self)

    override func copy(_ sender: Any?) {
        if selectedRange().length == 0 {
            copyWithoutSelection?()
        } else {
            super.copy(sender)
            selectionHighlight.blinkCopied()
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

    var wholeRange: NSRange { NSRange(location: 0, length: (string as NSString).length) }

    @discardableResult
    func replace(_ range: NSRange, with text: String) -> Bool {
        guard shouldChangeText(in: range, replacementString: text) else { return false }
        replaceCharacters(in: range, with: text)
        didChangeText()
        return true
    }

    var isCaretAtEnd: Bool {
        let selection = selectedRange()
        return selection.length == 0 && selection.location == (string as NSString).length
    }

    var isOnFirstLine: Bool {
        guard let fragment = lineFragment(containing: selectedRange().location) else { return false }
        return fragment.location == 0
    }

    var isOnLastLine: Bool {
        let selection = selectedRange()
        guard let layoutManager = layoutManager,
            let fragment = lineFragment(containing: selection.location + selection.length)
        else { return true }
        return NSMaxRange(fragment) >= layoutManager.numberOfGlyphs && !string.hasSuffix("\n")
    }

    private func lineFragment(containing location: Int) -> NSRange? {
        guard let layoutManager = layoutManager else { return nil }
        let length = (string as NSString).length
        let glyphs = layoutManager.numberOfGlyphs
        guard length > 0, glyphs > 0 else { return NSRange(location: 0, length: 0) }
        if location >= length, string.hasSuffix("\n") { return nil }
        let glyph = min(layoutManager.glyphIndexForCharacter(at: min(location, length - 1)), glyphs - 1)
        var fragment = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &fragment)
        return fragment
    }
}
