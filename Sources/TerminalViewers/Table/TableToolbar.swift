import AppKit
import InterfaceKit

final class TableToolbar: NSObject {
    private enum Layout {
        static let filterWidth: CGFloat = 180
        static let filterMinimumWidth: CGFloat = 90
        static let filterPriority = NSLayoutConstraint.Priority.defaultLow - 2
    }

    var onFilter: ((String) -> Void)?
    var onToggleHeader: (() -> Void)?
    var onSaveInViewOrder: (() -> Void)?
    var onSelectSheet: ((Int) -> Void)?

    let filterField = NSSearchField()
    let countLabel = ViewerControls.label()
    let sheetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let optionsButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private var headerItem: NSMenuItem?

    init(allowsStructuralEdits: Bool) {
        super.init()
        configureFilter()
        configureOptions(allowsStructuralEdits: allowsStructuralEdits)
        sheetPopup.controlSize = ViewerControls.controlSize
        sheetPopup.font = .systemFont(ofSize: ViewerControls.fontSize)
        sheetPopup.target = self
        sheetPopup.action = #selector(sheetChosen)
    }

    func show(hasHeader: Bool) { headerItem?.state = hasHeader ? .on : .off }

    func show(sheets: [String], selected: Int) {
        sheetPopup.removeAllItems()
        sheetPopup.addItems(withTitles: sheets)
        sheetPopup.selectItem(at: selected)
    }

    private func configureFilter() {
        filterField.placeholderString = ViewerCopy.filterPlaceholder
        filterField.controlSize = ViewerControls.controlSize
        filterField.font = .systemFont(ofSize: ViewerControls.fontSize)
        filterField.sendsSearchStringImmediately = false
        filterField.target = self
        filterField.action = #selector(filterChanged)
        let preferredWidth = filterField.widthAnchor.constraint(equalToConstant: Layout.filterWidth)
        preferredWidth.priority = Layout.filterPriority
        NSLayoutConstraint.activate([
            preferredWidth,
            filterField.widthAnchor.constraint(greaterThanOrEqualToConstant: Layout.filterMinimumWidth),
            filterField.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.filterWidth),
        ])
        filterField.setContentCompressionResistancePriority(Layout.filterPriority, for: .horizontal)
    }

    private func configureOptions(allowsStructuralEdits: Bool) {
        optionsButton.controlSize = ViewerControls.controlSize
        optionsButton.bezelStyle = .push
        optionsButton.isBordered = false
        optionsButton.imagePosition = .imageOnly
        optionsButton.toolTip = ViewerCopy.tableOptions
        guard let menu = optionsButton.menu else { return }
        let title = NSMenuItem()
        title.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: ViewerCopy.tableOptions)
        menu.addItem(title)
        headerItem = menu.add(ViewerCopy.firstRowIsHeader) { [weak self] in self?.onToggleHeader?() }
        if allowsStructuralEdits {
            menu.add(ViewerCopy.saveInViewOrder) { [weak self] in self?.onSaveInViewOrder?() }
        }
    }

    @objc private func filterChanged() { onFilter?(filterField.stringValue) }

    @objc private func sheetChosen() { onSelectSheet?(sheetPopup.indexOfSelectedItem) }
}
