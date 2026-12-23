import AppKit
import InterfaceKit
import TerminalCore

final class GroupHeaderCellView: NSTableCellView, PaletteApplying {
    private enum Layout {
        static let leading: CGFloat = 4
        static let trailing: CGFloat = 8
        static let bottom: CGFloat = 4
    }

    let titleLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.captionFontSize, weight: .semibold))
    let countLabel = PanelStyle.label(font: PanelStyle.digits(PanelStyle.captionFontSize))

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        countLabel.alignment = .right
        for view in [titleLabel, countLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.leading),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.bottom),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor),
            countLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.trailing),
            countLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette) {
        titleLabel.textColor = NSColor(palette.muted)
        countLabel.textColor = NSColor(palette.muted)
    }
}
