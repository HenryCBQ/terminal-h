import AppKit
import InterfaceKit
import TerminalCore

final class HeroValueView: NSStackView {
    private enum Layout {
        static var valueFontSize: CGFloat { PanelStyle.scaled(24) }
        static var spacing: CGFloat { PanelStyle.scaled(6) }
    }

    let valueLabel = PanelStyle.label(font: PanelStyle.digits(Layout.valueFontSize, weight: .semibold))
    let detailLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.secondaryFontSize + 0.5))

    init(detail: String) {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .firstBaseline
        spacing = Layout.spacing
        detailLabel.stringValue = detail
        valueLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        valueLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        [valueLabel, detailLabel, spacer].forEach(addArrangedSubview)
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette) {
        valueLabel.textColor = NSColor(palette.foreground)
        detailLabel.textColor = NSColor(palette.muted)
    }
}
