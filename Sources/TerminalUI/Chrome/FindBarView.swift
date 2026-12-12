import AppKit
import TerminalEngine

final class FindBarView: NSView, NSSearchFieldDelegate {
    static let size = NSSize(width: 360, height: 36)

    var onQuery: ((String) -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onClose: (() -> Void)?

    private let field = NSSearchField()
    private let counter = NSTextField(labelWithString: "")
    private let previous = SymbolButton(symbol: "chevron.up", help: "Anterior (⇧⌘G)")
    private let next = SymbolButton(symbol: "chevron.down", help: "Siguiente (⌘G)")
    private let close = SymbolButton(symbol: "xmark", help: "Cerrar (esc)")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.borderWidth = 1
        shadow = NSShadow()
        field.placeholderString = "Buscar en la salida"
        field.focusRingType = .none
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.delegate = self
        field.target = self
        field.action = #selector(queryChanged)
        counter.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        counter.alignment = .right
        previous.onClick = { [weak self] in self?.onPrevious?() }
        next.onClick = { [weak self] in self?.onNext?() }
        close.onClick = { [weak self] in self?.onClose?() }
        [field, counter, previous, next, close].forEach(addSubview)
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let button: CGFloat = 24
        let y = (bounds.height - button) / 2
        close.frame = NSRect(x: bounds.width - 6 - button, y: y, width: button, height: button)
        next.frame = close.frame.offsetBy(dx: -button - 2, dy: 0)
        previous.frame = next.frame.offsetBy(dx: -button - 2, dy: 0)
        counter.frame = NSRect(x: previous.frame.minX - 86, y: (bounds.height - 16) / 2, width: 80, height: 16)
        field.frame = NSRect(x: 8, y: (bounds.height - 24) / 2, width: counter.frame.minX - 14, height: 24)
    }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        layer?.borderColor = AppTheme.divider.cgColor
        shadow?.shadowColor = NSColor.black.withAlphaComponent(AppTheme.palette.isLight ? 0.12 : 0.35)
        shadow?.shadowBlurRadius = 12
        counter.textColor = AppTheme.muted
        [previous, next, close].forEach { $0.needsDisplay = true }
    }

    func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    var query: String { field.stringValue }

    func update(_ state: FindState) {
        if state.needle.isEmpty {
            counter.stringValue = ""
        } else if state.total == 0 {
            counter.stringValue = state.isSearching ? "Buscando…" : "Sin resultados"
        } else if let selected = state.selected {
            counter.stringValue = "\(selected + 1) de \(state.total)"
        } else {
            counter.stringValue = "\(state.total) \(state.total == 1 ? "resultado" : "resultados")"
        }
    }

    @objc private func queryChanged() { onQuery?(field.stringValue) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { onPrevious?() } else { onNext?() }
            return true
        case #selector(cancelOperation(_:)):
            onClose?()
            return true
        default:
            return false
        }
    }
}
