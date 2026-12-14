import AppKit
import TerminalCore

final class IconTextCellView: NSTableCellView, PaletteApplying {
    private enum Layout {
        static let spacing: CGFloat = 6
        static let secondarySpacing: CGFloat = 0
    }

    let icon = NSImageView()
    let title = PanelStyle.label()
    let subtitle = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    let trailing = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    let badge = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize, weight: .semibold))
    var isDimmed = false
    var emphasis: HexColor?
    private var palette: ThemePalette = .midnight

    init(identifier: NSUserInterfaceItemIdentifier, iconSize: CGFloat, showsSubtitle: Bool) {
        super.init(frame: .zero)
        self.identifier = identifier
        imageView = icon
        textField = title
        icon.imageScaling = .scaleProportionallyUpOrDown
        trailing.alignment = .right
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        badge.alignment = .center
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        let texts = NSStackView(views: showsSubtitle ? [title, subtitle] : [title])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = Layout.secondarySpacing
        for view in [icon, texts, badge, trailing] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: iconSize),
            icon.heightAnchor.constraint(equalToConstant: iconSize),
            texts.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Layout.spacing),
            texts.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.leadingAnchor.constraint(greaterThanOrEqualTo: texts.trailingAnchor, constant: Layout.spacing),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: Layout.spacing),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.spacing),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func apply(palette: ThemePalette) {
        self.palette = palette
        title.textColor = NSColor(panel: emphasis ?? (isDimmed ? palette.muted : palette.foreground))
        badge.textColor = NSColor(panel: emphasis ?? palette.muted)
        subtitle.textColor = NSColor(panel: palette.muted)
        trailing.textColor = NSColor(panel: palette.muted)
        icon.contentTintColor = NSColor(panel: palette.muted)
    }
}
