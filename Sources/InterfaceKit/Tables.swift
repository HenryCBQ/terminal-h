import AppKit

extension NSTableView {
    public var visibleRows: Range<Int> {
        let visible = rows(in: visibleRect)
        return visible.location..<visible.location + visible.length
    }

    public func reuse<View: NSView>(_ identifier: NSUserInterfaceItemIdentifier, orMake make: () -> View) -> View {
        if let view = makeView(withIdentifier: identifier, owner: nil) as? View { return view }
        let view = make()
        view.identifier = identifier
        return view
    }

    public func select(row: Int, scrolling: Bool = true) {
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        if scrolling { scrollRowToVisible(row) }
    }
}
