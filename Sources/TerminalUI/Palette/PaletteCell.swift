import AppKit
import InterfaceKit
import TerminalCore

final class PaletteRowView: NSTableRowView {
    private static let selectionInset: CGFloat = 2
    private static let selectionRadius: CGFloat = 7

    override func drawSelection(in dirtyRect: NSRect) {
        AppTheme.selection.setFill()
        let rect = bounds.insetBy(dx: Self.selectionInset, dy: Self.selectionInset)
        NSBezierPath(roundedRect: rect, xRadius: Self.selectionRadius, yRadius: Self.selectionRadius).fill()
    }

    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

final class PaletteCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("PaletteCell")
    private static let dangerMark = "⚠︎ "

    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let badge = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        title.lineBreakMode = .byTruncatingTail
        detail.lineBreakMode = .byTruncatingTail
        badge.alignment = .right
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        for view in [title, detail, badge] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            title.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -10),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -10),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ entry: PaletteEntry) {
        title.font = .systemFont(ofSize: AppTheme.zoomed(13.5), weight: .medium)
        detail.font = .monospacedSystemFont(ofSize: AppTheme.zoomed(11.5), weight: .regular)
        badge.font = .systemFont(ofSize: AppTheme.zoomed(11), weight: .medium)
        title.stringValue = entry.title
        title.textColor = AppTheme.foreground
        detail.textColor = AppTheme.muted
        detail.stringValue = entry.detail
        detail.isHidden = entry.detail.isEmpty
        badge.stringValue = entry.isDangerous ? Self.dangerMark + entry.badge : entry.badge
        badge.textColor = entry.isDangerous ? AppTheme.danger : AppTheme.muted
    }
}
