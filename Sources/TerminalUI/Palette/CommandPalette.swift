import AppKit
import TerminalCore

private final class PalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

public final class CommandPalette: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate,
    NSWindowDelegate
{
    private enum Mode {
        case search
        case fill(snippet: Snippet, placeholders: [Snippet.Placeholder], index: Int, values: [String: String])
    }

    private enum Layout {
        static var width: CGFloat { AppTheme.zoomed(660) }
        static var rowHeight: CGFloat { AppTheme.zoomed(46) }
        static let visibleRows = 9
        static let topOffset: CGFloat = 90
        static let cornerRadius: CGFloat = 12
    }

    private enum Copy {
        static let header = "PALETA DE COMANDOS"
        static let searchPlaceholder = "Buscar comandos y acciones…  (git, aws, docker, brew…)"
        static let searchFooter = "↑↓ moverse   ↵ escribir en la terminal   ⌘↵ ejecutar   esc cerrar"
        static let fillFooter = "↵ siguiente   ⌘↵ ejecutar   esc volver"
        static let dangerFooter = "⚠︎ comando delicado: se escribirá pero no se ejecutará   ↵ siguiente   esc volver"
    }

    private let catalog: SnippetCatalog
    private let onCommand: (AppCommand) -> Void
    public var onPreviewTheme: ((ThemePalette?) -> Void)?
    public var onChooseTheme: ((ThemePalette) -> Void)?
    private var previewing = false
    private var selectingProgrammatically = false
    private let panel = PalettePanel(
        contentRect: NSRect(x: 0, y: 0, width: Layout.width, height: 400),
        styleMask: [.borderless], backing: .buffered, defer: true)
    private let field = NSTextField()
    private let header = NSTextField(labelWithString: "")
    private let preview = NSTextField(labelWithString: "")
    private let footer = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private var heightConstraint: NSLayoutConstraint!
    private var widthConstraint: NSLayoutConstraint?
    private var results: [PaletteEntry] = []
    private var searchIndex: PaletteIndex?
    private var lastQuery = ""
    private var mode = Mode.search
    private weak var target: WorkspaceWindowController?

    public init(catalog: SnippetCatalog, onCommand: @escaping (AppCommand) -> Void) {
        self.catalog = catalog
        self.onCommand = onCommand
        super.init()
        buildInterface()
    }

    public func toggle(over controller: WorkspaceWindowController) {
        if panel.isVisible {
            dismiss(refocus: true)
            return
        }
        target = controller
        lastQuery = ""
        applyZoom()
        enterSearch()
        guard let parent = controller.window, let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        let origin = NSPoint(
            x: parent.frame.midX - size.width / 2, y: parent.frame.maxY - Layout.topOffset - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        parent.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    private func buildInterface() {
        panel.isFloatingPanel = true
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.delegate = self
        panel.appearance = AppTheme.appearance

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = Layout.cornerRadius
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.layer?.borderColor = AppTheme.divider.cgColor
        panel.contentView = background

        configureLabels()
        configureTable()
        layout(in: background)
    }

    private func configureLabels() {
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = AppTheme.foreground
        field.delegate = self
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byTruncatingTail
        header.textColor = AppTheme.accent
        preview.textColor = AppTheme.foreground
        preview.lineBreakMode = .byTruncatingMiddle
        footer.textColor = AppTheme.muted
        applyZoom()
    }

    private func applyZoom() {
        field.font = .systemFont(ofSize: AppTheme.zoomed(18))
        header.font = .systemFont(ofSize: AppTheme.zoomed(11), weight: .semibold)
        preview.font = .monospacedSystemFont(ofSize: AppTheme.zoomed(13), weight: .regular)
        footer.font = .systemFont(ofSize: AppTheme.zoomed(11))
        table.rowHeight = Layout.rowHeight
        widthConstraint?.constant = Layout.width
    }

    private func configureTable() {
        table.addTableColumn(NSTableColumn(identifier: .init("entry")))
        table.headerView = nil
        table.rowHeight = Layout.rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(rowDoubleClicked)
        table.refusesFirstResponder = true
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
    }

    private func layout(in background: NSView) {
        let separator = NSBox()
        separator.boxType = .separator
        for view in [field, header, preview, separator, scroll, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        let width = background.widthAnchor.constraint(equalToConstant: Layout.width)
        widthConstraint = width
        heightConstraint = scroll.heightAnchor.constraint(
            equalToConstant: Layout.rowHeight * CGFloat(Layout.visibleRows))
        NSLayoutConstraint.activate([
            width,
            header.topAnchor.constraint(equalTo: background.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            header.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            field.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            field.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            preview.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 6),
            preview.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            preview.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            separator.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 8),
            separator.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -6),
            heightConstraint,
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            footer.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            footer.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            footer.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -8),
        ])
    }

    private func dismiss(refocus: Bool) {
        guard panel.isVisible else { return }
        endPreview()
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        guard refocus else { return }
        target?.window?.makeKeyAndOrderFront(nil)
        target?.focusActivePane()
    }

    public func windowDidResignKey(_ notification: Notification) {
        dismiss(refocus: false)
    }

    private func leaveCurrentStep() {
        guard case .fill(let snippet, let placeholders, let index, var values) = mode else {
            dismiss(refocus: true)
            return
        }
        values[placeholders[index].name] = field.stringValue
        if index > 0 {
            enterFill(snippet, placeholders: placeholders, index: index - 1, values: values)
        } else {
            enterSearch(query: lastQuery)
        }
    }

    private func enterSearch(query: String = "") {
        mode = .search
        field.stringValue = query
        field.placeholderAttributedString = placeholder(Copy.searchPlaceholder)
        header.stringValue = Copy.header
        preview.stringValue = ""
        preview.isHidden = true
        footer.stringValue = Copy.searchFooter
        updateResults()
    }

    private func enterFill(
        _ snippet: Snippet, placeholders: [Snippet.Placeholder], index: Int, values: [String: String]
    ) {
        mode = .fill(snippet: snippet, placeholders: placeholders, index: index, values: values)
        let current = placeholders[index]
        header.stringValue =
            "\(snippet.category.uppercased()) · \(snippet.title)  —  \(index + 1)/\(placeholders.count)"
        field.placeholderAttributedString = placeholder(current.name)
        field.stringValue = values[current.name] ?? current.defaultValue ?? ""
        field.currentEditor()?.selectAll(nil)
        preview.isHidden = false
        footer.stringValue = snippet.isDangerous ? Copy.dangerFooter : Copy.fillFooter
        results = []
        table.reloadData()
        heightConstraint.constant = 0
        updatePreview()
        resizePanel()
    }

    private func placeholder(_ text: String) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [.foregroundColor: AppTheme.muted, .font: NSFont.systemFont(ofSize: AppTheme.zoomed(18))])
    }

    private func updatePreview() {
        guard case .fill(let snippet, let placeholders, let index, var values) = mode else { return }
        values[placeholders[index].name] = field.stringValue
        preview.stringValue = "$ " + snippet.render(snippet.resolvedValues(values))
    }

    private func updateResults() {
        if searchIndex?.snippets != catalog.all {
            searchIndex = PaletteIndex(
                commands: AppCommand.allCases.filter(\.showsInPalette), snippets: catalog.all,
                themes: ThemePalette.all)
        }
        results = searchIndex?.rank(query: field.stringValue, lastUsed: catalog.lastUsed) ?? []
        selectingProgrammatically = true
        table.reloadData()
        if !results.isEmpty {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        selectingProgrammatically = false
        endPreview()
        heightConstraint.constant = Layout.rowHeight * CGFloat(min(max(results.count, 1), Layout.visibleRows))
        resizePanel()
    }

    private func resizePanel() {
        guard panel.parent != nil, let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        var frame = panel.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        panel.setFrame(frame, display: true)
    }

    private func choose(run: Bool) {
        switch mode {
        case .search:
            guard results.indices.contains(table.selectedRow) else { return }
            switch results[table.selectedRow] {
            case .command(let command):
                dismiss(refocus: true)
                onCommand(command)
            case .theme(let theme):
                previewing = false
                dismiss(refocus: true)
                onChooseTheme?(theme)
            case .snippet(let snippet):
                catalog.recordUse(snippet)
                let placeholders = snippet.placeholders
                if placeholders.isEmpty {
                    deliver(snippet.command, run: run && !snippet.isDangerous)
                } else {
                    enterFill(snippet, placeholders: placeholders, index: 0, values: [:])
                }
            }
        case .fill(let snippet, let placeholders, let index, var values):
            values[placeholders[index].name] = field.stringValue
            if index + 1 < placeholders.count && !run {
                enterFill(snippet, placeholders: placeholders, index: index + 1, values: values)
                return
            }
            if run, let missing = snippet.firstMissingPlaceholder(values) {
                NSSound.beep()
                enterFill(snippet, placeholders: placeholders, index: missing, values: values)
                return
            }
            deliver(snippet.render(snippet.resolvedValues(values)), run: run && !snippet.isDangerous)
        }
    }

    private func deliver(_ text: String, run: Bool) {
        let controller = target
        dismiss(refocus: true)
        if run { controller?.run(text) } else { controller?.type(text) }
    }

    @objc private func rowDoubleClicked() { choose(run: false) }

    public func controlTextDidChange(_ notification: Notification) {
        switch mode {
        case .search:
            lastQuery = field.stringValue
            updateResults()
        case .fill: updatePreview()
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            choose(run: NSApp.currentEvent?.modifierFlags.contains(.command) ?? false)
        case #selector(NSResponder.cancelOperation(_:)):
            leaveCurrentStep()
        default:
            return false
        }
        return true
    }

    private func moveSelection(by delta: Int) {
        guard case .search = mode, !results.isEmpty else { return }
        let row = max(0, min(results.count - 1, table.selectedRow + delta))
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        guard !selectingProgrammatically, case .search = mode, results.indices.contains(table.selectedRow) else {
            return
        }
        if case .theme(let theme) = results[table.selectedRow] {
            previewing = true
            onPreviewTheme?(theme)
        } else {
            endPreview()
        }
    }

    private func endPreview() {
        guard previewing else { return }
        previewing = false
        onPreviewTheme?(nil)
    }

    public func applyTheme() {
        panel.appearance = AppTheme.appearance
        panel.contentView?.layer?.borderColor = AppTheme.divider.cgColor
        field.textColor = AppTheme.foreground
        header.textColor = AppTheme.accent
        preview.textColor = AppTheme.foreground
        footer.textColor = AppTheme.muted
        table.reloadData()
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell =
            tableView.makeView(withIdentifier: PaletteCell.identifier, owner: nil) as? PaletteCell ?? PaletteCell()
        cell.configure(results[row])
        return cell
    }

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        PaletteRowView()
    }
}
