import AppKit

enum BannerStyle {
    case warning
    case danger
    case info
}

struct BannerAction {
    let title: String
    let handler: () -> Void
}

struct BannerModel {
    let style: BannerStyle
    let message: String
    let actions: [BannerAction]
}

enum BannerSlot: Int, CaseIterable {
    case disk
    case content
    case notice
}

final class ViewerBanner: NSView {
    enum Layout {
        static let horizontalInset: CGFloat = 12
        static let verticalInset: CGFloat = 6
        static let spacing: CGFloat = 8
        static let fontSize: CGFloat = 12
        static let fillAlpha: CGFloat = 0.16
    }

    private let model: BannerModel
    private let label = NSTextField(wrappingLabelWithString: "")
    private let icon = NSImageView()
    private var buttons: [NSButton] = []

    init(model: BannerModel, theme: ViewerTheme) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = model.message
        label.font = .systemFont(ofSize: Layout.fontSize)
        label.isSelectable = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        icon.image = NSImage(systemSymbolName: Self.symbolName(model.style), accessibilityDescription: nil)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        buttons = model.actions.enumerated().map { index, action in
            let button = NSButton(title: action.title, target: self, action: #selector(runAction(_:)))
            button.tag = index
            button.bezelStyle = .push
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            button.setContentHuggingPriority(.required, for: .horizontal)
            return button
        }
        let stack = NSStackView(views: [icon, label] + buttons)
        stack.orientation = .horizontal
        stack.spacing = Layout.spacing
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.edgeInsets = NSEdgeInsets(
            top: Layout.verticalInset, left: Layout.horizontalInset, bottom: Layout.verticalInset,
            right: Layout.horizontalInset)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        apply(theme: theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func apply(theme: ViewerTheme) {
        let tint: NSColor
        switch model.style {
        case .warning: tint = theme.warning
        case .danger: tint = theme.danger
        case .info: tint = theme.accent
        }
        layer?.backgroundColor = theme.chrome.blended(withFraction: Layout.fillAlpha, of: tint)?.cgColor
        icon.contentTintColor = tint
        label.textColor = theme.foreground
    }

    @objc private func runAction(_ sender: NSButton) {
        guard model.actions.indices.contains(sender.tag) else { return }
        model.actions[sender.tag].handler()
    }

    private static func symbolName(_ style: BannerStyle) -> String {
        switch style {
        case .warning: return "exclamationmark.triangle.fill"
        case .danger: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }
}
