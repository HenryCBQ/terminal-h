import AppKit

final class DataColumn: NSTableColumn {
    let dataIndex: Int

    init(dataIndex: Int) {
        self.dataIndex = dataIndex
        super.init(identifier: NSUserInterfaceItemIdentifier(dataIndex < 0 ? "row" : "c\(dataIndex)"))
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var isRowNumber: Bool { dataIndex < 0 }
}

final class DataCellView: NSTableCellView {
    enum Layout {
        static let horizontalInset: CGFloat = 6
        static let activeInset: CGFloat = 1
        static let activeLineWidth: CGFloat = 1.5
    }

    let field = NSTextField(labelWithString: "")
    var styleGeneration = -1
    var activeColor: NSColor = .controlAccentColor
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isActive else { return }
        activeColor.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: Layout.activeInset, dy: Layout.activeInset))
        path.lineWidth = Layout.activeLineWidth
        path.stroke()
    }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = false
        field.isSelectable = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.wraps = false
        field.cell?.isScrollable = false
        field.focusRingType = .none
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.horizontalInset),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.horizontalInset),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

final class DataRowView: NSTableRowView {
    var selectionColor: NSColor = .selectedContentBackgroundColor {
        didSet { if selectionColor != oldValue { needsDisplay = true } }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectionColor.setFill()
        bounds.fill()
    }
}

final class DataTableView: NSTableView {
    var ownUndoManager: UndoManager?
    var onCopy: (() -> Bool)?
    var onPaste: (() -> Bool)?
    var onKey: ((NSEvent) -> Bool)?
    var onPress: ((Int, Int) -> Void)?
    var canPaste: () -> Bool = { false }

    @objc func copy(_ sender: Any?) {
        if onCopy?() != true { NSSound.beep() }
    }

    @objc func paste(_ sender: Any?) {
        if onPaste?() != true { NSSound.beep() }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return !selectedRowIndexes.isEmpty }
        if item.action == #selector(paste(_:)) { return canPaste() }
        return super.validateUserInterfaceItem(item)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onPress?(row(at: point), column(at: point))
        super.mouseDown(with: event)
    }

    override var undoManager: UndoManager? {
        ownUndoManager ?? super.undoManager
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return super.menu(for: event)
    }
}

final class DataHeaderView: NSTableHeaderView {
    var fill: NSColor = .windowBackgroundColor
    var divider: NSColor = .separatorColor

    override func draw(_ dirtyRect: NSRect) {
        fill.setFill()
        dirtyRect.fill()
        if let tableView {
            let columns = tableView.columnIndexes(in: dirtyRect)
            for column in columns {
                let rect = headerRect(ofColumn: column)
                tableView.tableColumns[column].headerCell.draw(withFrame: rect, in: self)
            }
        }
        divider.setFill()
        NSRect(x: dirtyRect.minX, y: bounds.maxY - 1, width: dirtyRect.width, height: 1).fill()
    }
}

final class DataHeaderCell: NSTableHeaderCell {
    enum Layout {
        static let horizontalInset: CGFloat = 8
        static let indicatorWidth: CGFloat = 14
    }

    var fill: NSColor = .windowBackgroundColor
    var titleColor: NSColor = .labelColor
    var mutedColor: NSColor = .secondaryLabelColor
    var divider: NSColor = .separatorColor
    var titleFont: NSFont = .systemFont(ofSize: 12, weight: .semibold)
    var sortKey: String?
    var alignsRight = false

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        fill.setFill()
        cellFrame.fill()
        divider.setFill()
        NSRect(x: cellFrame.maxX - 1, y: cellFrame.minY + 5, width: 1, height: cellFrame.height - 10).fill()
        let sort = (controlView as? NSTableHeaderView)?.tableView?.sortDescriptors.first
        let isSorted = sort?.key != nil && sort?.key == sortKey
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = alignsRight ? .right : .left
        let attributes: [NSAttributedString.Key: Any] = [
            .font: titleFont, .foregroundColor: alignsRight ? mutedColor : titleColor, .paragraphStyle: paragraph,
        ]
        let lineHeight = titleFont.ascender - titleFont.descender
        var titleRect = cellFrame.insetBy(dx: Layout.horizontalInset, dy: 0)
        titleRect.origin.y = cellFrame.minY + (cellFrame.height - lineHeight) / 2
        titleRect.size.height = lineHeight
        if isSorted { titleRect.size.width -= Layout.indicatorWidth }
        (stringValue as NSString).draw(
            with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes)
        if isSorted, let sort {
            let arrow = (sort.ascending ? "▲" : "▼") as NSString
            let arrowAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: titleFont.pointSize * 0.7), .foregroundColor: mutedColor,
            ]
            let size = arrow.size(withAttributes: arrowAttributes)
            arrow.draw(
                at: NSPoint(x: titleRect.maxX + 2, y: cellFrame.minY + (cellFrame.height - size.height) / 2),
                withAttributes: arrowAttributes)
        }
    }
}
