import AppKit
import InterfaceKit
import SystemProbe

extension FilesPanelController: NSSearchFieldDelegate {
    var emptySearchMessage: String {
        if search.isWaitingForIndex { return FilesPanelCopy.searching }
        return search.isPartial ? FilesPanelCopy.noResultsPartial : FilesPanelCopy.noResults
    }

    func focusSearch() {
        _ = view
        view.window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    func search(for query: String) {
        searchField.stringValue = query
        searchChanged()
    }

    @objc func searchChanged() {
        search.search(searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        if !search.isSearching {
            searchResults = nil
            outline.reloadData()
            restoreExpansion()
        }
        renderPlaceholder()
    }

    func show(results files: [IndexedFile]) {
        guard let rootPath else { return }
        rememberExpansion()
        let base = URL(fileURLWithPath: rootPath, isDirectory: true)
        searchResults = files.map { FileNode(searchResult: $0, under: base) }
        outline.reloadData()
        if !files.isEmpty { outline.select(row: 0, scrolling: false) }
        renderPlaceholder()
    }

    private func rememberExpansion() {
        guard expandedBeforeSearch == nil, searchResults == nil else { return }
        expandedBeforeSearch = (0..<outline.numberOfRows).compactMap { row in
            node(atRow: row).flatMap { outline.isItemExpanded($0) ? $0.resolvedPath : nil }
        }
    }

    private func restoreExpansion() {
        guard let paths = expandedBeforeSearch else { return }
        expandedBeforeSearch = nil
        for path in paths.sorted(by: { $0.count < $1.count }) {
            if let node = root?.node(atResolvedPath: path) { outline.expandItem(node) }
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === searchField, let searchResults, !searchResults.isEmpty else { return false }
        let selected = max(outline.selectedRow, 0)
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            guard let node = node(atRow: selected) else { return false }
            open(node)
        case #selector(NSResponder.moveDown(_:)):
            outline.select(row: min(selected + 1, searchResults.count - 1))
        case #selector(NSResponder.moveUp(_:)):
            outline.select(row: max(selected - 1, 0))
        default:
            return false
        }
        return true
    }
}
