import AppKit
import InterfaceKit
import TerminalCore

final class SidebarTabBar: NSView {
    private enum Layout {
        static var buttonSize: CGFloat { PanelStyle.scaled(32) }
        static let spacing: CGFloat = 4
        static let symbolSize: CGFloat = 17
        static let pillRadius: CGFloat = 6
        static let pillAlpha: CGFloat = 0.16
    }

    var onSelect: ((SidebarSection) -> Void)?
    private var buttons: [SidebarSection: NSButton] = [:]
    private var palette: ThemePalette
    private(set) var selected: SidebarSection = .files

    init(palette: ThemePalette) {
        self.palette = palette
        super.init(frame: .zero)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = Layout.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        for section in SidebarSection.allCases {
            let button = HoverButton()
            button.image = PanelStyle.symbol(
                section.symbolName, description: section.title, pointSize: Layout.symbolSize)
            button.target = self
            button.action = #selector(tapped(_:))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.toolTip = section.title
            button.setAccessibilityLabel(section.title)
            button.identifier = NSUserInterfaceItemIdentifier(section.rawValue)
            button.wantsLayer = true
            button.layer?.cornerRadius = Layout.pillRadius
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
                button.heightAnchor.constraint(equalToConstant: Layout.buttonSize),
            ])
            buttons[section] = button
            stack.addArrangedSubview(button)
        }
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        render()
    }

    required init?(coder: NSCoder) { nil }

    func select(_ section: SidebarSection) {
        selected = section
        render()
    }

    func apply(palette: ThemePalette) {
        self.palette = palette
        render()
    }

    @objc private func tapped(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let section = SidebarSection(rawValue: raw) else { return }
        select(section)
        onSelect?(section)
    }

    private func render() {
        for (section, button) in buttons {
            let isSelected = section == selected
            button.contentTintColor = NSColor(isSelected ? palette.accent : palette.muted)
            button.layer?.backgroundColor =
                isSelected ? NSColor(palette.accent, alpha: Layout.pillAlpha).cgColor : NSColor.clear.cgColor
            button.setAccessibilityValue(isSelected ? section.title : nil)
        }
    }
}
