import AppKit
import TerminalCore

extension VTSurfaceView {
    enum FindStyle {
        static let matchAlpha: CGFloat = 0.28
        static let selectedAlpha: CGFloat = 0.6
        static let borderWidth: CGFloat = 1
        static let sliceBudget: TimeInterval = 0.004
        static let sliceInterval: TimeInterval = 1.0 / 60
    }

    func find(_ needle: String) {
        guard !needle.isEmpty else {
            endFind()
            publishFindState(FindState())
            return
        }
        guard let search = findSearch ?? VTSearch(terminal: terminal) else { return }
        findSearch = search
        if search.needle != needle { search.update(needle: needle) }
        pumpFind()
    }

    func findNext() {
        guard let search = findSearch else { return }
        search.selectNext()
        afterFindSelection()
    }

    func findPrevious() {
        guard let search = findSearch else { return }
        search.selectPrevious()
        afterFindSelection()
    }

    func endFind() {
        findTimer?.invalidate()
        findTimer = nil
        guard let search = findSearch else { return }
        search.end()
        findSearch = nil
        applyFindViewport(VTSearchViewport())
        publishFindState(FindState())
    }

    func updateFindHighlights() {
        guard let search = findSearch else { return }
        applyFindViewport(search.viewportMatches())
        if !search.isComplete { scheduleFindSlices() }
        publishFindState(currentFindState(search))
    }

    func drawFindHighlights(in context: CGContext, rows: ClosedRange<Int>) {
        guard !findViewport.matches.isEmpty || !findViewport.selected.isEmpty else { return }
        let accent = palette.accent
        let match = CGColor(srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: FindStyle.matchAlpha)
        context.setFillColor(match)
        for highlight in findViewport.matches where rows.contains(highlight.row) {
            context.fill(findRect(highlight))
        }
        guard !findViewport.selected.isEmpty else { return }
        let selected = CGColor(
            srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: FindStyle.selectedAlpha)
        let border = CGColor(srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: 1)
        context.setFillColor(selected)
        context.setStrokeColor(border)
        context.setLineWidth(FindStyle.borderWidth)
        for highlight in findViewport.selected where rows.contains(highlight.row) {
            let rect = findRect(highlight)
            context.fill(rect)
            context.stroke(rect.insetBy(dx: FindStyle.borderWidth / 2, dy: FindStyle.borderWidth / 2))
        }
    }

    private func findRect(_ highlight: VTSearchHighlight) -> CGRect {
        cellRect(
            column: highlight.columns.lowerBound, row: highlight.row,
            width: highlight.columns.upperBound - highlight.columns.lowerBound + 1)
    }

    private func pumpFind() {
        guard let search = findSearch else { return }
        let complete = search.advance(budget: FindStyle.sliceBudget)
        applyFindViewport(search.viewportMatches())
        if complete {
            findTimer?.invalidate()
            findTimer = nil
        } else {
            scheduleFindSlices()
        }
        publishFindState(currentFindState(search))
    }

    private func scheduleFindSlices() {
        guard findTimer == nil else { return }
        let timer = Timer(timeInterval: FindStyle.sliceInterval, repeats: true) { [weak self] timer in
            guard let self, self.findSearch != nil, !self.session.isClosed else {
                timer.invalidate()
                return
            }
            self.pumpFind()
        }
        RunLoop.main.add(timer, forMode: .common)
        findTimer = timer
    }

    private func afterFindSelection() {
        guard let search = findSearch else { return }
        publishFindState(currentFindState(search))
        scheduleRefresh()
    }

    private func applyFindViewport(_ viewport: VTSearchViewport) {
        guard viewport != findViewport else { return }
        let rows = findViewport.rows.union(viewport.rows)
        findViewport = viewport
        rows.forEach { setNeedsDisplay(rowRect($0)) }
    }

    private func currentFindState(_ search: VTSearch) -> FindState {
        FindState(
            needle: search.needle, total: search.totalMatches, selected: search.selectedIndex,
            isSearching: !search.needle.isEmpty && !search.isComplete)
    }

    private func publishFindState(_ state: FindState) {
        guard state != findState else { return }
        findState = state
        onFindStateChange?(state)
    }
}
