import AppKit

final class MessageViewer: NSObject, ViewerContent {
    enum Layout {
        static let iconSize: CGFloat = 64
        static let spacing: CGFloat = 10
        static let titleSize: CGFloat = 15
        static let detailSize: CGFloat = 12
        static let maximumWidth: CGFloat = 420
    }

    let view = NSView()
    let kindDescription: String
    private let url: URL
    private let titleLabel: NSTextField
    private let detailLabel: NSTextField

    init(url: URL, title: String, detail: String, kindDescription: String, theme: ViewerTheme) {
        self.url = url
        self.kindDescription = kindDescription
        titleLabel = NSTextField(labelWithString: title)
        detailLabel = NSTextField(wrappingLabelWithString: detail)
        super.init()
        view.wantsLayer = true
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: url.path))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: Layout.iconSize).isActive = true
        icon.heightAnchor.constraint(equalToConstant: Layout.iconSize).isActive = true
        titleLabel.font = .systemFont(ofSize: Layout.titleSize, weight: .semibold)
        titleLabel.alignment = .center
        detailLabel.font = .systemFont(ofSize: Layout.detailSize)
        detailLabel.alignment = .center
        detailLabel.preferredMaxLayoutWidth = Layout.maximumWidth
        let buttonTitle =
            ExternalFiles.system.canOpen(url)
            ? ViewerCopy.openWithDefaultApp : ViewerCopy.revealInFinder
        let button = NSButton(title: buttonTitle, target: self, action: #selector(openExternally))
        button.bezelStyle = .push
        let stack = NSStackView(views: [icon, titleLabel, detailLabel, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = Layout.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.maximumWidth),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: Layout.spacing),
        ])
        apply(theme: theme)
    }

    var focusView: NSView? { nil }

    func reloadTask(from url: URL) -> ViewerReload {
        { {} }
    }

    func apply(theme: ViewerTheme) {
        view.layer?.backgroundColor = theme.background.cgColor
        titleLabel.textColor = theme.foreground
        detailLabel.textColor = theme.muted
    }

    @objc private func openExternally() {
        ExternalFiles.system.openSafely(url)
    }
}
