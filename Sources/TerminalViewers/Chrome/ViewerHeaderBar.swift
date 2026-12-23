import AppKit

final class ViewerHeaderBar: NSView {
    enum Layout {
        static let height: CGFloat = 40
        static let horizontalInset: CGFloat = 14
        static let spacing: CGFloat = 10
        static let iconSize: CGFloat = 18
        static let nameFontSize: CGFloat = 13
        static let nameMinimumWidth: CGFloat = 60
        static let detailFontSize: CGFloat = 12
    }

    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let accessoryStack = NSStackView()
    let zoomControl = ViewerZoomControl()
    private let divider = NSBox()
    private var theme: ViewerTheme
    private var fileName = ""
    private var fileURL: URL?
    private var isDirty = false

    init(theme: ViewerTheme) {
        self.theme = theme
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.font = .systemFont(ofSize: Layout.nameFontSize, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.maximumNumberOfLines = 1
        nameLabel.cell?.usesSingleLineMode = true
        nameLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: Layout.nameMinimumWidth).isActive = true
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.font = .systemFont(ofSize: Layout.detailFontSize)
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.maximumNumberOfLines = 1
        detailLabel.cell?.usesSingleLineMode = true
        detailLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        accessoryStack.orientation = .horizontal
        accessoryStack.spacing = Layout.spacing
        accessoryStack.setHuggingPriority(.required, for: .horizontal)
        accessoryStack.setClippingResistancePriority(.defaultLow, for: .horizontal)
        divider.boxType = .custom
        divider.borderWidth = 0
        let leading = NSStackView(views: [iconView, nameLabel, detailLabel])
        leading.orientation = .horizontal
        leading.spacing = Layout.spacing
        leading.setClippingResistancePriority(.defaultLow, for: .horizontal)
        for view in [leading, accessoryStack, divider] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Layout.height),
            iconView.widthAnchor.constraint(equalToConstant: Layout.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: Layout.iconSize),
            leading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.horizontalInset),
            leading.centerYAnchor.constraint(equalTo: centerYAnchor),
            accessoryStack.leadingAnchor.constraint(
                greaterThanOrEqualTo: leading.trailingAnchor, constant: Layout.spacing),
            accessoryStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.horizontalInset),
            accessoryStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
        ])
        apply(theme: theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func configure(url: URL) {
        fileName = url.lastPathComponent
        fileURL = url
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        nameLabel.toolTip = path
        iconView.toolTip = path
        let menu = NSMenu()
        let items: [(String, Selector)] = [
            (ViewerCopy.copyPath, #selector(copyPath)), (ViewerCopy.revealInFinder, #selector(revealInFinder)),
            (ViewerCopy.openWithDefaultApp, #selector(openWithDefaultApp)),
        ]
        for (title, action) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        self.menu = menu
        iconView.image = NSWorkspace.shared.icon(forFile: url.path)
        refreshName()
    }

    @objc private func copyPath() {
        guard let fileURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fileURL.path, forType: .string)
    }

    @objc private func revealInFinder() {
        guard let fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    @objc private func openWithDefaultApp() {
        guard let fileURL else { return }
        if LaunchSafety.mustRevealInsteadOfOpening(fileURL) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else {
            NSWorkspace.shared.open(fileURL)
        }
    }

    func setDirty(_ dirty: Bool) {
        guard dirty != isDirty else { return }
        isDirty = dirty
        refreshName()
    }

    func setDetail(_ text: String) {
        detailLabel.stringValue = text
    }

    func setAccessories(_ views: [NSView]) {
        accessoryStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, view) in (views + [zoomControl]).enumerated() {
            accessoryStack.addArrangedSubview(view)
            guard !view.isHidden else { continue }
            accessoryStack.setVisibilityPriority(
                NSStackView.VisibilityPriority(Float(index + 1)), for: view)
        }
    }

    func apply(theme: ViewerTheme) {
        self.theme = theme
        layer?.backgroundColor = theme.chrome.cgColor
        divider.fillColor = theme.divider
        detailLabel.textColor = theme.muted
        refreshName()
    }

    private func refreshName() {
        let text = NSMutableAttributedString()
        if isDirty {
            text.append(NSAttributedString(string: "● ", attributes: [.foregroundColor: theme.accent]))
        }
        text.append(NSAttributedString(string: fileName, attributes: [.foregroundColor: theme.foreground]))
        nameLabel.attributedStringValue = text
        nameLabel.font = .systemFont(ofSize: Layout.nameFontSize, weight: .semibold)
    }
}
