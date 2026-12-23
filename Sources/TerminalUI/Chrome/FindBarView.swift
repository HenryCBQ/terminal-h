import AppKit
import InterfaceKit
import TerminalEngine

final class FindBarView: NSView, NSSearchFieldDelegate {
    static var size: NSSize { NSSize(width: AppTheme.zoomed(360), height: AppTheme.zoomed(36)) }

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
        let button = AppTheme.zoomed(24)
        let y = (bounds.height - button) / 2
        close.frame = NSRect(x: bounds.width - 6 - button, y: y, width: button, height: button)
        next.frame = close.frame.offsetBy(dx: -button - 2, dy: 0)
        previous.frame = next.frame.offsetBy(dx: -button - 2, dy: 0)
        let counterSize = NSSize(width: AppTheme.zoomed(80), height: AppTheme.zoomed(16))
        counter.frame = NSRect(
            x: previous.frame.minX - counterSize.width - 6, y: (bounds.height - counterSize.height) / 2,
            width: counterSize.width, height: counterSize.height)
        field.frame = NSRect(x: 8, y: (bounds.height - button) / 2, width: counter.frame.minX - 14, height: button)
    }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        layer?.borderColor = AppTheme.divider.cgColor
        shadow?.shadowColor = NSColor.black.withAlphaComponent(AppTheme.palette.isLight ? 0.12 : 0.35)
        shadow?.shadowBlurRadius = 12
        counter.textColor = AppTheme.muted
        counter.font = .monospacedDigitSystemFont(ofSize: AppTheme.zoomed(11), weight: .regular)
        field.font = .systemFont(ofSize: AppTheme.zoomed(13))
        needsLayout = true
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
