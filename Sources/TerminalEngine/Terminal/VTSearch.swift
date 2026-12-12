import Foundation
internal import GhosttyVt

struct VTSearchHighlight: Equatable {
    let row: Int
    let columns: ClosedRange<Int>
}

struct VTSearchViewport: Equatable {
    var matches: [VTSearchHighlight] = []
    var selected: [VTSearchHighlight] = []

    var rows: Set<Int> { Set(matches.map(\.row) + selected.map(\.row)) }
}

final class VTSearch {
    private let terminal: VTTerminal
    private let handle: GhosttySearch
    private(set) var needle = ""

    init?(terminal: VTTerminal) {
        var search: GhosttySearch?
        let result = terminal.withLock { ghostty_search_new(nil, &search, $0) }
        guard result == GHOSTTY_SUCCESS, let search else { return nil }
        self.terminal = terminal
        handle = search
    }

    deinit {
        let search = handle
        terminal.withLock { _ in ghostty_search_free(search) }
    }

    func update(needle newNeedle: String) {
        needle = newNeedle
        let bytes = Array(newNeedle.utf8)
        terminal.withLock { _ in
            bytes.withUnsafeBufferPointer { buffer in
                var value = GhosttyString(ptr: buffer.baseAddress, len: buffer.count)
                _ = ghostty_search_set(handle, GHOSTTY_SEARCH_OPT_NEEDLE, &value)
            }
        }
    }

    @discardableResult
    func advance(budget: TimeInterval) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + budget
        var status = GHOSTTY_SEARCH_STATUS_COMPLETE
        repeat {
            guard ghostty_search_tick(handle, &status) == GHOSTTY_SUCCESS else { return true }
            switch status {
            case GHOSTTY_SEARCH_STATUS_COMPLETE: return true
            case GHOSTTY_SEARCH_STATUS_FEED_REQUIRED: terminal.withLock { _ in _ = ghostty_search_feed(handle) }
            default: break
            }
        } while ProcessInfo.processInfo.systemUptime < deadline
        return false
    }

    var isComplete: Bool {
        var status = GHOSTTY_SEARCH_STATUS_COMPLETE
        _ = ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_STATUS, &status)
        return status == GHOSTTY_SEARCH_STATUS_COMPLETE
    }

    var totalMatches: Int {
        var total = 0
        guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total) == GHOSTTY_SUCCESS else { return 0 }
        return total
    }

    var selectedIndex: Int? {
        var index = 0
        guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) == GHOSTTY_SUCCESS else {
            return nil
        }
        return index
    }

    @discardableResult
    func selectNext() -> Bool {
        terminal.withLock { _ in ghostty_search_select_next(handle) == GHOSTTY_SUCCESS }
    }

    @discardableResult
    func selectPrevious() -> Bool {
        terminal.withLock { _ in ghostty_search_select_prev(handle) == GHOSTTY_SUCCESS }
    }

    func end() {
        needle = ""
        terminal.withLock { _ in _ = ghostty_search_set(handle, GHOSTTY_SEARCH_OPT_NEEDLE, nil) }
    }

    func viewportMatches() -> VTSearchViewport {
        terminal.withLock { terminalHandle in
            _ = ghostty_search_feed(handle)
            let rows = Int(terminal.rows)
            let columns = Int(terminal.columns)
            var viewport = VTSearchViewport()
            for match in viewportSelections() {
                viewport.matches += Self.highlights(
                    of: match, terminal: terminalHandle, rows: rows, columns: columns)
            }
            var selected = GhosttySelection()
            if ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &selected) == GHOSTTY_SUCCESS {
                viewport.selected = Self.highlights(
                    of: selected, terminal: terminalHandle, rows: rows, columns: columns)
            }
            return viewport
        }
    }

    private func viewportSelections() -> [GhosttySelection] {
        var query = GhosttySelectionBuffer(ptr: nil, cap: 0, len: 0)
        let probe = ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &query)
        guard probe == GHOSTTY_OUT_OF_SPACE, query.len > 0 else { return [] }
        var selections = [GhosttySelection](repeating: GhosttySelection(), count: query.len)
        let written = selections.withUnsafeMutableBufferPointer { storage -> Int in
            var buffer = GhosttySelectionBuffer(ptr: storage.baseAddress, cap: storage.count, len: 0)
            guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &buffer) == GHOSTTY_SUCCESS else {
                return 0
            }
            return buffer.len
        }
        return Array(selections.prefix(written))
    }

    private static func highlights(
        of selection: GhosttySelection, terminal: GhosttyTerminal, rows: Int, columns: Int
    ) -> [VTSearchHighlight] {
        guard rows > 0, columns > 0 else { return [] }
        var first = viewportPoint(selection.start, terminal: terminal)
        var last = viewportPoint(selection.end, terminal: terminal)
        if let start = first, let end = last, (end.row, end.column) < (start.row, start.column) {
            swap(&first, &last)
        }
        let lastCell = (row: rows - 1, column: columns - 1)
        switch (first, last) {
        case (nil, nil): return []
        case (nil, let end?): first = (row: 0, column: 0); last = end
        case (let start?, nil): last = start.row < rows ? lastCell : start
        default: break
        }
        guard let start = first, var end = last, start.row < rows, end.row >= 0 else { return [] }
        if end.row >= rows { end = lastCell }
        let top = max(start.row, 0)
        guard top <= end.row else { return [] }
        return (top...end.row).compactMap { row in
            let from = row == start.row ? start.column : 0
            let to = row == end.row ? end.column : columns - 1
            let clampedFrom = min(max(from, 0), columns - 1)
            let clampedTo = min(max(to, 0), columns - 1)
            guard clampedFrom <= clampedTo else { return nil }
            return VTSearchHighlight(row: row, columns: clampedFrom...clampedTo)
        }
    }

    private static func viewportPoint(_ ref: GhosttyGridRef, terminal: GhosttyTerminal) -> (row: Int, column: Int)? {
        var ref = ref
        var coordinate = GhosttyPointCoordinate()
        guard
            ghostty_terminal_point_from_grid_ref(terminal, &ref, GHOSTTY_POINT_TAG_VIEWPORT, &coordinate)
                == GHOSTTY_SUCCESS
        else { return nil }
        return (Int(coordinate.y), Int(coordinate.x))
    }
}
