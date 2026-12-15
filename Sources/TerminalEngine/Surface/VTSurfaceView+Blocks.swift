import AppKit
import TerminalCore

struct VTBlockSpan: Equatable {
    let block: VTBlock
    let firstRow: Int
    let lastRow: Int
    let isFirst: Bool
}

extension VTSurfaceView {
    enum BlockStyle {
        static let barX: CGFloat = 4
        static let barWidth: CGFloat = 3
        static let failedTint: CGFloat = 0.07
        static let selectedTint: CGFloat = 0.16
        static let hoveredTint: CGFloat = 0.035
        static let badgeScale: CGFloat = 0.85
        static let badgeGapColumns = 2
        static let flashDuration: TimeInterval = 0.25
    }

    enum BlockCopy {
        static let copy = "Copiar"
        static let paste = "Pegar"
        static let copyCommand = "Copiar comando"
        static let copyOutput = "Copiar salida"
        static let copyAll = "Copiar comando y salida"
        static let copyPath = "Copiar ruta"

        static func open(_ url: URL) -> String {
            let name = url.isFileURL ? url.lastPathComponent : url.absoluteString
            let shown = name.count > 40 ? String(name.prefix(39)) + "…" : name
            return "Abrir «\(shown)»"
        }
    }

    func updateBlocks(force: Bool) {
        guard let state = terminal.blockState(unlessVersion: force ? nil : lastBlockVersion) else { return }
        let blocks = state.blocks
        lastBlockVersion = state.version
        lastBlockResolve = Date()
        reportActivity(blocks, isAlternateScreen: state.isAlternateScreen, isCursorAtPrompt: state.isCursorAtPrompt)
        let spans = state.isAlternateScreen ? [] : Self.spans(for: blocks, total: scrollbar.total)
        guard spans != blockSpans else { return }
        let changes = Self.changedRows(from: blockSpans, to: spans)
        blockSpans = spans
        if let selected = selectedBlockID, !spans.contains(where: { $0.block.id == selected }) {
            selectedBlockID = nil
        }
        invalidate(changes)
    }

    private func reportActivity(_ blocks: [VTBlock], isAlternateScreen: Bool, isCursorAtPrompt: Bool) {
        let activity = Self.activity(
            blocks: blocks, atPrompt: config.shellIntegration && !isAlternateScreen && isCursorAtPrompt)
        guard activity != shellActivity else { return }
        shellActivity = activity
        session.invalidateForegroundProcess()
        delegate?.terminalSurface(self, didChangeActivity: activity)
    }

    static func activity(blocks: [VTBlock], atPrompt: Bool) -> ShellActivity {
        var activity = ShellActivity()
        activity.isAtPrompt = atPrompt
        if let last = blocks.last(where: \.ran), last.finished == nil, !atPrompt {
            activity.runningCommand = last.command
        }
        if let finished = blocks.last(where: { $0.finished != nil }) {
            activity.lastCommand = finished.command
            activity.lastOutcome = finished.outcome
            activity.lastDuration = finished.duration
            activity.lastCommandID = finished.id
        }
        return activity
    }

    struct BlockRowChanges: Equatable {
        var fullRows: [ClosedRange<Int>] = []
        var gutterRows: [ClosedRange<Int>] = []
    }

    static func changedRows(from old: [VTBlockSpan], to new: [VTBlockSpan]) -> BlockRowChanges {
        var changes = BlockRowChanges()
        let previous = Dictionary(old.map { ($0.block.id, $0) }, uniquingKeysWith: { first, _ in first })
        let current = Dictionary(new.map { ($0.block.id, $0) }, uniquingKeysWith: { first, _ in first })
        for span in new {
            guard let before = previous[span.block.id] else {
                changes.fullRows.append(span.firstRow...span.lastRow)
                continue
            }
            guard before != span else { continue }
            if before.block == span.block, before.firstRow == span.firstRow, before.isFirst == span.isFirst {
                let low = min(before.lastRow, span.lastRow)
                let high = max(before.lastRow, span.lastRow)
                changes.fullRows.append(low...high)
                changes.gutterRows.append(span.firstRow...high)
            } else {
                changes.fullRows.append(min(before.firstRow, span.firstRow)...max(before.lastRow, span.lastRow))
            }
        }
        for span in old where current[span.block.id] == nil {
            changes.fullRows.append(span.firstRow...span.lastRow)
        }
        return changes
    }

    private func invalidate(_ changes: BlockRowChanges) {
        let visible = 0...max(frameState.rows.count - 1, 0)
        func viewportRange(_ rows: ClosedRange<Int>) -> ClosedRange<Int>? {
            let first = max(viewportRow(rows.lowerBound), visible.lowerBound)
            let last = min(viewportRow(rows.upperBound), visible.upperBound)
            return first <= last ? first...last : nil
        }
        for rows in changes.fullRows.compactMap(viewportRange) {
            setNeedsDisplay(blockRect(rows).insetBy(dx: 0, dy: -1))
        }
        for rows in changes.gutterRows.compactMap(viewportRange) {
            var rect = blockRect(rows)
            rect.size.width = Self.padding.width
            setNeedsDisplay(rect)
        }
    }

    static func spans(for blocks: [VTBlock], total: Int) -> [VTBlockSpan] {
        blocks.enumerated().map { index, block in
            let next = index + 1 < blocks.count ? blocks[index + 1].promptRow - 1 : total - 1
            return VTBlockSpan(
                block: block, firstRow: block.promptRow, lastRow: max(next, block.promptRow), isFirst: index == 0)
        }
    }

    func viewportRow(_ screenRow: Int) -> Int { screenRow - scrollbar.offset }

    func span(atViewportRow row: Int) -> VTBlockSpan? {
        let screenRow = row + scrollbar.offset
        return blockSpans.first { (($0.firstRow)...($0.lastRow)).contains(screenRow) }
    }

    private var ranSpans: [VTBlockSpan] { blockSpans.filter(\.block.ran) }

    private func visibleRange(of span: VTBlockSpan) -> ClosedRange<Int>? {
        let first = max(viewportRow(span.firstRow), 0)
        let last = min(viewportRow(span.lastRow), frameState.rows.count - 1)
        return first <= last ? first...last : nil
    }

    private func blockRect(_ rows: ClosedRange<Int>) -> CGRect {
        CGRect(
            x: 0, y: origin.y + CGFloat(rows.lowerBound) * font.cellHeight, width: bounds.width,
            height: CGFloat(rows.count) * font.cellHeight)
    }

    func drawBlockTints(in context: CGContext, rows: ClosedRange<Int>) {
        for span in blockSpans where span.block.ran {
            guard let visible = visibleRange(of: span), visible.overlaps(rows) else { continue }
            let id = span.block.id
            let tint: CGColor?
            if id == selectedBlockID || id == flashedBlockID {
                tint = cgColor(palette.accent, alpha: BlockStyle.selectedTint)
            } else if case .failed = span.block.outcome {
                tint = cgColor(palette.danger, alpha: BlockStyle.failedTint)
            } else if id == hoveredBlockID {
                tint = cgColor(palette.foreground, alpha: BlockStyle.hoveredTint)
            } else {
                tint = nil
            }
            guard let tint else { continue }
            context.setFillColor(tint)
            context.fill(blockRect(visible))
        }
    }

    func drawBlockChrome(in context: CGContext, rows: ClosedRange<Int>) {
        let scale = window?.backingScaleFactor ?? 2
        for span in blockSpans {
            guard let visible = visibleRange(of: span), visible.overlaps(rows) else { continue }
            let rect = blockRect(visible)
            let promptRow = viewportRow(span.firstRow)
            if !span.isFirst, promptRow == visible.lowerBound {
                context.setFillColor(cgColor(palette.divider, alpha: 1))
                context.fill(CGRect(x: 0, y: rect.minY, width: bounds.width, height: 1 / scale))
            }
            if let bar = barColor(for: span.block) {
                let barRect = CGRect(
                    x: BlockStyle.barX, y: rect.minY + 2, width: BlockStyle.barWidth, height: max(rect.height - 4, 2))
                context.setFillColor(bar)
                context.addPath(CGPath(roundedRect: barRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
                context.fillPath()
            }
            if promptRow == visible.lowerBound, visible.contains(promptRow) {
                drawBadge(for: span.block, row: promptRow, in: context)
            }
        }
    }

    private func barColor(for block: VTBlock) -> CGColor? {
        if block.id == selectedBlockID { return cgColor(palette.accent, alpha: 1) }
        guard block.ran else { return nil }
        switch block.outcome {
        case .running: return cgColor(palette.accent, alpha: 0.8)
        case .failed: return cgColor(palette.danger, alpha: 1)
        case .interrupted: return cgColor(palette.muted, alpha: 0.8)
        case .succeeded, .unknown: return nil
        }
    }

    private func drawBadge(for block: VTBlock, row: Int, in context: CGContext) {
        guard block.ran, let text = CommandDuration.badge(seconds: block.duration, outcome: block.outcome) else {
            return
        }
        let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: font.size * BlockStyle.badgeScale, weight: .medium)
        let fill: CGColor
        if case .failed = block.outcome {
            fill = cgColor(palette.danger, alpha: 1)
        } else {
            fill = cgColor(palette.muted, alpha: 1)
        }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): badgeFont,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): fill,
                ]))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let columns = Int((width / font.cellWidth).rounded(.up)) + BlockStyle.badgeGapColumns
        let cells = frameState.rows[row]
        guard columns < cells.count,
            cells.suffix(columns).allSatisfy({ ($0.text.isEmpty || $0.text == " ") && $0.background == nil })
        else { return }
        let right = origin.x + CGFloat(cells.count) * font.cellWidth
        let baselineY = origin.y + CGFloat(row) * font.cellHeight + font.baseline
        context.saveGState()
        context.translateBy(x: 0, y: baselineY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: right - width, y: 0)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private func cgColor(_ hex: HexColor, alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: hex.red, green: hex.green, blue: hex.blue, alpha: alpha)
    }

    func selectBlock(atViewportRow row: Int) {
        guard let span = span(atViewportRow: row), span.block.ran else {
            deselectBlock()
            return
        }
        selectedBlockID = selectedBlockID == span.block.id ? nil : span.block.id
        needsDisplay = true
    }

    func deselectBlock() {
        guard selectedBlockID != nil else { return }
        selectedBlockID = nil
        needsDisplay = true
    }

    func setHoveredBlock(atViewportRow row: Int?) {
        let id = row.flatMap { span(atViewportRow: $0) }.flatMap { $0.block.ran ? $0.block.id : nil }
        guard id != hoveredBlockID else { return }
        hoveredBlockID = id
        needsDisplay = true
    }

    func moveBlockSelection(forward: Bool) {
        let spans = ranSpans
        guard !spans.isEmpty else {
            NSSound.beep()
            return
        }
        let current = selectedBlockID.flatMap { id in spans.firstIndex { $0.block.id == id } }
        let target: Int
        switch (current, forward) {
        case (nil, false): target = spans.count - 1
        case (nil, true): return
        case (let index?, false): target = max(index - 1, 0)
        case (let index?, true):
            guard index + 1 < spans.count else {
                deselectBlock()
                terminal.scrollToBottom()
                scheduleRefresh()
                return
            }
            target = index + 1
        }
        selectedBlockID = spans[target].block.id
        reveal(spans[target])
        needsDisplay = true
    }

    private func reveal(_ span: VTBlockSpan) {
        let top = viewportRow(span.firstRow)
        let bottom = viewportRow(span.lastRow)
        let rows = frameState.rows.count
        if top < 0 || (bottom >= rows && span.lastRow - span.firstRow < rows) {
            let delta = top < 0 ? top : bottom - rows + 1
            terminal.scrollViewport(by: delta)
            revealScrollbar()
            scheduleRefresh()
        } else if bottom >= rows {
            terminal.scrollViewport(by: top)
            revealScrollbar()
            scheduleRefresh()
        }
    }

    private var targetSpan: VTBlockSpan? {
        if let id = selectedBlockID, let span = blockSpans.first(where: { $0.block.id == id }) { return span }
        return ranSpans.last
    }

    func copyBlock(command: Bool, output: Bool, span chosen: VTBlockSpan? = nil) {
        guard let span = chosen ?? targetSpan else {
            NSSound.beep()
            return
        }
        var parts: [String] = []
        if command, let text = terminal.blockCommand(id: span.block.id), !text.isEmpty { parts.append(text) }
        if output, let text = terminal.blockOutput(id: span.block.id, untilRow: span.lastRow), !text.isEmpty {
            parts.append(text)
        }
        let text = parts.joined(separator: "\n")
        guard !text.isEmpty else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flash(span.block.id)
    }

    private func flash(_ id: Int) {
        flashedBlockID = id
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + BlockStyle.flashDuration) { [weak self] in
            guard let self, self.flashedBlockID == id else { return }
            self.flashedBlockID = nil
            self.needsDisplay = true
        }
    }

    func blockMenu(atViewportRow row: Int, link: URL? = nil) -> NSMenu {
        let menu = NSMenu()
        if let link {
            menu.addItem(BlockMenuItem(title: BlockCopy.open(link)) { [weak self] in self?.follow(link) })
            if link.isFileURL {
                menu.addItem(
                    BlockMenuItem(title: BlockCopy.copyPath) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(VTFileLink(url: link).file.path, forType: .string)
                    })
            }
            menu.addItem(.separator())
        }
        if terminal.hasSelection {
            menu.addItem(BlockMenuItem(title: BlockCopy.copy) { [weak self] in self?.copy(nil) })
        }
        if let span = span(atViewportRow: row), span.block.ran {
            menu.addItem(
                BlockMenuItem(title: BlockCopy.copyCommand) { [weak self] in
                    self?.copyBlock(command: true, output: false, span: span)
                })
            menu.addItem(
                BlockMenuItem(title: BlockCopy.copyOutput) { [weak self] in
                    self?.copyBlock(command: false, output: true, span: span)
                })
            menu.addItem(
                BlockMenuItem(title: BlockCopy.copyAll) { [weak self] in
                    self?.copyBlock(command: true, output: true, span: span)
                })
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(BlockMenuItem(title: BlockCopy.paste) { [weak self] in self?.paste(nil) })
        return menu
    }
}

final class BlockMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("BlockMenuItem is never decoded") }

    @objc private func run() { handler() }
}
