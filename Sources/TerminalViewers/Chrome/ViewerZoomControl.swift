import AppKit

final class ViewerZoomControl: NSStackView {
    private enum Layout {
        static let spacing: CGFloat = 2
        static let valueWidth: CGFloat = 74
        static let stepWidth: CGFloat = 30
    }

    var onZoom: ((ViewerZoomStep) -> Void)?

    private let valueButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private var mode = ViewerZoomMode.none

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = Layout.spacing
        valueButton.controlSize = ViewerControls.controlSize
        valueButton.font = .monospacedDigitSystemFont(ofSize: ViewerControls.fontSize, weight: .regular)
        valueButton.bezelStyle = .push
        valueButton.toolTip = ViewerCopy.zoomLevel
        valueButton.widthAnchor.constraint(equalToConstant: Layout.valueWidth).isActive = true
        let less = step("minus", ViewerCopy.zoomOut, #selector(zoomOut))
        let more = step("plus", ViewerCopy.zoomIn, #selector(zoomIn))
        [less, valueButton, more].forEach(addArrangedSubview)
        setHuggingPriority(.required, for: .horizontal)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func update(mode newMode: ViewerZoomMode, scale: CGFloat) {
        isHidden = newMode == .none
        if newMode != mode || valueButton.numberOfItems == 0 {
            mode = newMode
            rebuildMenu()
        }
        valueButton.item(at: 0)?.title = ViewerCopy.zoomPercent(scale)
    }

    private func step(_ symbol: String, _ help: String, _ action: Selector) -> NSButton {
        let button = ViewerControls.button("", target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        button.imagePosition = .imageOnly
        button.toolTip = help
        button.setAccessibilityLabel(help)
        button.widthAnchor.constraint(equalToConstant: Layout.stepWidth).isActive = true
        return button
    }

    private func rebuildMenu() {
        valueButton.removeAllItems()
        valueButton.addItem(withTitle: "")
        add(mode == .fitted ? ViewerCopy.zoomToFit : ViewerCopy.normalSize, step: .reset)
        valueButton.menu?.addItem(.separator())
        for preset in ViewerZoom.presets { add(ViewerCopy.zoomPercent(preset), step: .scale(preset)) }
    }

    private func add(_ title: String, step: ViewerZoomStep) {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = step
        valueButton.menu?.addItem(item)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let step = sender.representedObject as? ViewerZoomStep else { return }
        onZoom?(step)
    }

    @objc private func zoomIn() { onZoom?(.zoomIn) }

    @objc private func zoomOut() { onZoom?(.zoomOut) }
}
