import AppKit
import InterfaceKit
import TerminalCore

final class LegendRow: NSStackView {
    private enum Layout {
        static var dotSize: CGFloat { PanelStyle.scaled(8) }
        static var spacing: CGFloat { PanelStyle.scaled(7) }
    }

    let dot = NSView()
    let nameLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize - 0.5))
    let valueLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.rowFontSize - 0.5))

    init(name: String, showsDot: Bool = true) {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = Layout.spacing
        nameLabel.stringValue = name
        valueLabel.alignment = .right
        valueLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        dot.wantsLayer = true
        dot.layer?.cornerRadius = Layout.dotSize / 2
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: Layout.dotSize),
            dot.heightAnchor.constraint(equalToConstant: Layout.dotSize),
        ])
        dot.isHidden = !showsDot
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        [dot, nameLabel, spacer, valueLabel].forEach(addArrangedSubview)
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette, dotColor: NSColor?) {
        nameLabel.textColor = NSColor(palette.muted)
        valueLabel.textColor = NSColor(palette.foreground)
        dot.layer?.backgroundColor = dotColor?.cgColor
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
