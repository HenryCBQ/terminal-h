import AppKit
import TerminalCore

final class SystemCardView: NSView {
    private enum Layout {
        static var padding: CGFloat { PanelStyle.scaled(12) }
        static var spacing: CGFloat { PanelStyle.scaled(8) }
        static let borderWidth: CGFloat = 1
        static let titleKerning: CGFloat = 0.6
    }

    let titleLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.captionFontSize, weight: .semibold))
    let valueLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize + 0.5, weight: .medium))
    let body = NSStackView()
    var valueIsMuted = false

    init(title: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = PanelStyle.cardCornerRadius
        layer?.borderWidth = Layout.borderWidth
        titleLabel.stringValue = title.uppercased()
        titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        valueLabel.alignment = .right
        let header = NSStackView(views: [titleLabel, NSView(), valueLabel])
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = Layout.spacing
        body.orientation = .vertical
        body.alignment = .width
        body.spacing = Layout.spacing
        let stack = NSStackView(views: [header, body])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = Layout.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.padding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.padding),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Layout.padding),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.padding),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            body.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette) {
        layer?.backgroundColor = NSColor(panel: palette.background, alpha: palette.isLight ? 0.9 : 0.55).cgColor
        layer?.borderColor = NSColor(panel: palette.divider).cgColor
        let muted = NSColor(panel: palette.muted)
        titleLabel.attributedStringValue = NSAttributedString(
            string: titleLabel.stringValue,
            attributes: [
                .font: titleLabel.font ?? PanelStyle.font(), .foregroundColor: muted, .kern: Layout.titleKerning,
            ])
        valueLabel.textColor = valueIsMuted ? muted : NSColor(panel: palette.foreground)
    }

    static func fixedHeight(_ view: NSView, _ height: CGFloat) -> NSView {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }
}
