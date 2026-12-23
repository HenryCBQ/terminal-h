struct TabCollection {
    private(set) var tabs: [WorkspaceTab] = []
    private(set) var selectedIndex = 0

    var count: Int { tabs.count }

    var isEmpty: Bool { tabs.isEmpty }

    var current: WorkspaceTab? { tab(at: selectedIndex) }

    var panes: [any WorkspacePane] { tabs.flatMap(\.panes) }

    var nearestToSelection: [WorkspaceTab] {
        tabs.indices.sorted { abs($0 - selectedIndex) < abs($1 - selectedIndex) }.map { tabs[$0] }
    }

    func tab(at index: Int) -> WorkspaceTab? { tabs.indices.contains(index) ? tabs[index] : nil }

    func index(of tab: WorkspaceTab) -> Int? { tabs.firstIndex { $0 === tab } }

    func tab(containing pane: any WorkspacePane) -> WorkspaceTab? {
        tabs.first { tab in tab.panes.contains { $0 === pane } }
    }

    func index(cycling forward: Bool) -> Int { (selectedIndex + (forward ? 1 : count - 1)) % count }

    mutating func select(_ index: Int) { selectedIndex = index }

    mutating func insertAfterSelected(_ tab: WorkspaceTab) { insert(tab, at: isEmpty ? 0 : selectedIndex + 1) }

    mutating func insert(_ tab: WorkspaceTab, at index: Int) {
        tabs.insert(tab, at: index)
        selectedIndex = index
    }

    mutating func move(from: Int, to: Int) {
        guard tabs.indices.contains(from), tabs.indices.contains(to) else { return }
        let selected = current
        tabs.insert(tabs.remove(at: from), at: to)
        selectedIndex = selected.flatMap(index(of:)) ?? 0
    }

    mutating func remove(_ tab: WorkspaceTab) -> (removed: Bool, wasSelected: Bool) {
        guard let index = index(of: tab) else { return (false, false) }
        let wasSelected = index == selectedIndex
        tabs.remove(at: index)
        if index < selectedIndex { selectedIndex -= 1 }
        selectedIndex = max(min(selectedIndex, tabs.count - 1), 0)
        return (true, wasSelected)
    }
}
