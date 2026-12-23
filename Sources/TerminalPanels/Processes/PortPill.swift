import AppKit
import InterfaceKit
import TerminalCore

final class PortPill: NSView, PaletteApplying {
    private enum Layout {
        static var horizontalPadding: CGFloat { PanelStyle.scaled(5) }
        static var verticalPadding: CGFloat { PanelStyle.scaled(1) }
        static var cornerRadius: CGFloat { PanelStyle.scaled(4) }
        static let backgroundAlpha: CGFloat = 0.16
        static let compression = NSLayoutConstraint.Priority(751)
    }

    private let label = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize, weight: .medium))

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Layout.cornerRadius
        label.lineBreakMode = .byClipping
        label.setContentCompressionResistancePriority(Layout.compression, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.horizontalPadding),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.horizontalPadding),
            label.topAnchor.constraint(equalTo: topAnchor, constant: Layout.verticalPadding),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.verticalPadding),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette) {
        label.textColor = NSColor(palette.accent)
        layer?.backgroundColor = NSColor(palette.accent, alpha: Layout.backgroundAlpha).cgColor
    }
}
