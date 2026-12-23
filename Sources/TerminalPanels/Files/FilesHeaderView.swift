import AppKit
import InterfaceKit
import TerminalCore

final class FilesHeaderView: NSStackView {
    private enum Layout {
        static var buttonSize: CGFloat { PanelStyle.scaled(26) }
        static let folderSymbolSize: CGFloat = 14
        static let spacing: CGFloat = 8
    }

    let placesButton: NSButton
    private let hiddenButton: NSButton
    private let upButton: NSButton
    private let goHereButton: NSButton
    private let folderIcon = NSImageView()
    private let folderLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.rowFontSize, weight: .semibold))
    private var showsHidden = false
    private var palette = ThemePalette.midnight

    init(target: AnyObject, places: Selector, hidden: Selector, up: Selector, goHere: Selector) {
        placesButton = PanelStyle.iconButton(
            symbol: "externaldrive", toolTip: FilesPanelCopy.places, target: target, action: places)
        hiddenButton = PanelStyle.iconButton(
            symbol: "eye", toolTip: FilesPanelCopy.showHidden, target: target, action: hidden)
        upButton = PanelStyle.iconButton(symbol: "arrow.up", toolTip: FilesPanelCopy.goUp, target: target, action: up)
        goHereButton = PanelStyle.iconButton(
            symbol: "terminal", toolTip: FilesPanelCopy.goHere, target: target, action: goHere)
        super.init(frame: .zero)
        folderIcon.image = PanelStyle.symbol(
            "folder.fill", description: FilesPanelCopy.folder, pointSize: Layout.folderSymbolSize)
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        orientation = .horizontal
        spacing = Layout.spacing
        distribution = .fill
        translatesAutoresizingMaskIntoConstraints = false
        [folderIcon, folderLabel, placesButton, hiddenButton, upButton, goHereButton].forEach(addArrangedSubview)
        for fixed in [folderIcon, placesButton, hiddenButton, upButton, goHereButton] {
            fixed.setContentHuggingPriority(.required, for: .horizontal)
            fixed.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        for button in [placesButton, hiddenButton, upButton, goHereButton] {
            button.widthAnchor.constraint(equalToConstant: Layout.buttonSize).isActive = true
        }
    }

    required init?(coder: NSCoder) { nil }

    func show(path: String?) {
        let name = path.map { $0 == "/" ? "/" : ($0 as NSString).lastPathComponent }
        folderLabel.stringValue = name ?? FilesPanelCopy.noFolder
        folderLabel.toolTip = path.map { ($0 as NSString).abbreviatingWithTildeInPath }
        upButton.isEnabled = path.map { $0 != "/" } ?? false
        goHereButton.isEnabled = path != nil
    }

    func show(hiddenFiles: Bool) {
        showsHidden = hiddenFiles
        let title = hiddenFiles ? FilesPanelCopy.hideHidden : FilesPanelCopy.showHidden
        hiddenButton.image = PanelStyle.symbol(hiddenFiles ? "eye.fill" : "eye.slash", description: title)
        hiddenButton.toolTip = title
        hiddenButton.setAccessibilityLabel(title)
        tintHiddenButton()
    }

    func apply(palette: ThemePalette) {
        self.palette = palette
        folderIcon.contentTintColor = NSColor(palette.accent)
        folderLabel.textColor = NSColor(palette.foreground)
        [upButton, goHereButton, placesButton].forEach { $0.contentTintColor = NSColor(palette.muted) }
        tintHiddenButton()
    }

    private func tintHiddenButton() {
        hiddenButton.contentTintColor = NSColor(showsHidden ? palette.accent : palette.muted)
    }
}
