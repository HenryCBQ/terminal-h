import AppKit

struct SuggestionItem: Equatable {
    let title: String
    let detail: String
    let symbol: String
    let isWarning: Bool
}

final class SuggestionListView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static var rowHeight: CGFloat { AppTheme.zoomed(26) }
    private static let chromeHeight: CGFloat = 30
    static let maximumRows = 8

    var onChoose: ((Int) -> Void)?

    private let header = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private(set) var items: [SuggestionItem] = []
    private var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    var preferredHeight: CGFloat {
        CGFloat(min(max(items.count, 1), Self.maximumRows)) * Self.rowHeight + Self.chromeHeight
    }

    var selectedIndex: Int { table.selectedRow }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        shadow = NSShadow()
        header.font = .systemFont(ofSize: 10.5, weight: .semibold)
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(choose)
        table.action = #selector(choose)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        layer?.borderColor = AppTheme.divider.cgColor
        shadow?.shadowColor = NSColor.black.withAlphaComponent(AppTheme.palette.isLight ? 0.12 : 0.4)
        shadow?.shadowBlurRadius = 16
        header.textColor = AppTheme.muted
        table.reloadData()
    }

    func show(title: String, items newItems: [SuggestionItem], font newFont: NSFont) {
        header.stringValue = title
        items = newItems
        table.rowHeight = Self.rowHeight
        header.font = .systemFont(ofSize: AppTheme.zoomed(10.5), weight: .semibold)
        font = NSFont(descriptor: newFont.fontDescriptor, size: max(newFont.pointSize - 0.5, 11)) ?? newFont
        table.reloadData()
        if !items.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
    }

    func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let next = min(max(table.selectedRow + delta, 0), items.count - 1)
        table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    @objc private func choose() {
        guard table.clickedRow >= 0 || table.selectedRow >= 0 else { return }
        onChoose?(table.clickedRow >= 0 ? table.clickedRow : table.selectedRow)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        table.enumerateAvailableRowViews { row, _ in row.needsDisplay = true }
        for index in 0..<items.count {
            (table.view(atColumn: 0, row: index, makeIfNecessary: false) as? SuggestionCell)?.isSelected =
                index == table.selectedRow
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("suggestion")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? SuggestionCell ?? SuggestionCell()
        cell.identifier = identifier
        cell.configure(items[row], font: font, selected: row == tableView.selectedRow)
        return cell
    }
}

final class SuggestionCell: NSView {
    private var item: SuggestionItem?
    private var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    var isSelected = false {
        didSet { if oldValue != isSelected { needsDisplay = true } }
    }

    func configure(_ item: SuggestionItem, font: NSFont, selected: Bool) {
        self.item = item
        self.font = font
        isSelected = selected
        needsDisplay = true
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }

    override func accessibilityLabel() -> String? {
        guard let item else { return nil }
        return item.detail.isEmpty ? item.title : item.title + ", " + item.detail
    }

    override func isAccessibilitySelected() -> Bool { isSelected }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        if isSelected {
            AppTheme.accent.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        var x: CGFloat = 10
        if let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: AppTheme.zoomed(10), weight: .medium))
        {
            let tinted = image.tinted(item.isWarning ? AppTheme.danger : AppTheme.muted)
            tinted.draw(
                in: NSRect(
                    x: x, y: (bounds.height - tinted.size.height) / 2, width: tinted.size.width,
                    height: tinted.size.height))
            x += 18
        }
        let detail = NSAttributedString(
            string: item.detail,
            attributes: [.font: NSFont.systemFont(ofSize: AppTheme.zoomed(10.5)), .foregroundColor: AppTheme.muted])
        let detailWidth = item.detail.isEmpty ? 0 : detail.size().width + 12
        let title = NSAttributedString(
            string: item.title.replacingOccurrences(of: "\n", with: " ⏎ "),
            attributes: [.font: font, .foregroundColor: AppTheme.foreground, .paragraphStyle: Self.truncating])
        let height = title.size().height
        title.draw(
            in: NSRect(
                x: x, y: (bounds.height - height) / 2, width: max(bounds.width - x - detailWidth - 8, 0),
                height: height))
        if detailWidth > 0 {
            let size = detail.size()
            detail.draw(at: NSPoint(x: bounds.width - size.width - 10, y: (bounds.height - size.height) / 2))
        }
    }

    override var isFlipped: Bool { true }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()
}
