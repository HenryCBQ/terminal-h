import AppKit
import TerminalCore

final class ProcessCellView: NSTableCellView, PaletteApplying {
    enum Kind {
        case name, numeric
    }

    private enum Layout {
        static let dotSize: CGFloat = 6
        static let dotLeading: CGFloat = 4
        static let spacing: CGFloat = 5
        static let trailing: CGFloat = 6
        static var nameMinimumWidth: CGFloat { PanelStyle.scaled(36) }
        static let spacerHugging = NSLayoutConstraint.Priority(1)
        static let nameMinimumPriority = NSLayoutConstraint.Priority(752)
    }

    let label: NSTextField
    let detail = PanelStyle.label(font: PanelStyle.digits(PanelStyle.secondaryFontSize))
    let icon = NSImageView()
    private let pill = PortPill()
    private let dot = NSView()
    private var palette: ThemePalette = .midnight
    var showsDot = false {
        didSet { applyDotColor() }
    }
    var tone = UsageLevel.normal {
        didSet { applyTextColor() }
    }
    var usesEmphasis = false {
        didSet {
            guard usesEmphasis != oldValue else { return }
            label.font = PanelStyle.font(PanelStyle.rowFontSize, weight: usesEmphasis ? .medium : .regular)
        }
    }

    init(identifier: NSUserInterfaceItemIdentifier, kind: Kind) {
        label = PanelStyle.label(
            font: kind == .name ? PanelStyle.font() : PanelStyle.digits(PanelStyle.secondaryFontSize + 0.5))
        super.init(frame: .zero)
        self.identifier = identifier
        textField = label
        switch kind {
        case .name: layoutName()
        case .numeric: layoutValue(alignment: .right)
        }
    }

    required init?(coder: NSCoder) { nil }

    private func layoutValue(alignment: NSTextAlignment) {
        label.alignment = alignment
        label.lineBreakMode = alignment == .right ? .byClipping : .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.spacing),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.trailing),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func layoutName() {
        imageView = icon
        label.lineBreakMode = .byTruncatingTail
        detail.alignment = .right
        detail.lineBreakMode = .byClipping
        detail.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        detail.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        icon.imageScaling = .scaleProportionallyUpOrDown
        dot.wantsLayer = true
        dot.layer?.cornerRadius = Layout.dotSize / 2
        let spacer = NSView()
        spacer.setContentHuggingPriority(Layout.spacerHugging, for: .horizontal)
        spacer.setContentCompressionResistancePriority(Layout.spacerHugging, for: .horizontal)
        let stack = NSStackView(views: [dot, icon, label, pill, spacer, detail])
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.spacing = Layout.spacing
        stack.detachesHiddenViews = true
        let nameMinimum = label.widthAnchor.constraint(greaterThanOrEqualToConstant: Layout.nameMinimumWidth)
        nameMinimum.priority = Layout.nameMinimumPriority
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let iconSize = PanelStyle.iconSize
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: Layout.dotSize),
            dot.heightAnchor.constraint(equalToConstant: Layout.dotSize),
            icon.widthAnchor.constraint(equalToConstant: iconSize),
            icon.heightAnchor.constraint(equalToConstant: iconSize),
            nameMinimum,
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.dotLeading),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.trailing),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func show(icon image: NSImage?, ports: String, detail text: String) {
        icon.image = image
        icon.isHidden = image == nil
        pill.text = ports
        pill.isHidden = ports.isEmpty
        detail.stringValue = text
        detail.isHidden = text.isEmpty
    }

    func apply(palette: ThemePalette) {
        self.palette = palette
        detail.textColor = NSColor(panel: palette.muted)
        pill.apply(palette: palette)
        applyTextColor()
        applyDotColor()
    }

    private func applyTextColor() {
        let color: HexColor =
            switch tone {
            case .normal: palette.foreground
            case .elevated: palette.warning
            case .high: palette.danger
            }
        label.textColor = NSColor(panel: color)
    }

    private func applyDotColor() {
        dot.layer?.backgroundColor = showsDot ? NSColor(panel: palette.accent).cgColor : NSColor.clear.cgColor
    }
}
