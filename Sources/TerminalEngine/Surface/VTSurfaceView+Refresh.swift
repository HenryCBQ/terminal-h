import AppKit
import TerminalCore

extension VTSurfaceView {
    func refresh() {
        if let heldSince = terminal.renderHoldStart {
            let waitingSince = holdSkippedSince ?? heldSince
            holdSkippedSince = waitingSince
            let remaining = Self.renderHoldTimeout - Date().timeIntervalSince(waitingSince)
            if remaining > 0 {
                scheduleHoldRecheck(after: remaining)
                return
            }
        }
        holdSkippedSince = nil
        let interval = Self.signposter.beginInterval("frame")
        defer { Self.signposter.endInterval("frame", interval) }

        let previousCursor = frameState.cursor
        let dirty = reader.update(from: terminal, into: &frameState)
        switch dirty {
        case .none: break
        case .all: needsDisplay = true
        case .rows(let rows): rows.forEach { setNeedsDisplay(rowRect($0)) }
        }
        if previousCursor != frameState.cursor {
            setNeedsDisplay(rowRect(previousCursor.row))
            setNeedsDisplay(rowRect(frameState.cursor.row))
        }
        let scrolled = updateScrollbar()
        let now = Date()
        let stale = dirty != .none && now.timeIntervalSince(lastBlockResolve) >= Self.blockResolveInterval
        updateBlocks(force: scrolled || stale)
        updateFindHighlights()
    }

    private func scheduleHoldRecheck(after delay: TimeInterval) {
        guard !holdRecheckScheduled else { return }
        holdRecheckScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.holdRecheckScheduled = false
            self.scheduleRefresh()
        }
    }

    @discardableResult
    private func updateScrollbar() -> Bool {
        let current = terminal.scrollbar
        guard current != scrollbar else { return false }
        let wasVisible = scrollbar.isScrolledBack
        scrollbar = current
        if wasVisible || current.isScrolledBack || Date() < scrollbarVisibleUntil { setNeedsDisplay(scrollbarTrack) }
        return true
    }

    func revealScrollbar() {
        scrollbarVisibleUntil = Date().addingTimeInterval(Self.scrollbarLinger)
        setNeedsDisplay(scrollbarTrack)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrollbarLinger + 0.05) { [weak self] in
            guard let self else { return }
            self.setNeedsDisplay(self.scrollbarTrack)
        }
    }
}
