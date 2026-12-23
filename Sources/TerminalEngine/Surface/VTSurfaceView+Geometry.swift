import AppKit
import TerminalCore

extension VTSurfaceView {
    private static let liveResizeInterval: TimeInterval = 0.05

    var scrollbarTrack: NSRect {
        NSRect(
            x: bounds.maxX - VTScrollbarGeometry.hitWidth, y: 0, width: VTScrollbarGeometry.hitWidth,
            height: bounds.height)
    }

    var origin: CGPoint { CGPoint(x: Self.padding.width, y: Self.padding.height) }

    func rowRect(_ row: Int) -> NSRect {
        NSRect(x: 0, y: origin.y + CGFloat(row) * font.cellHeight - 1, width: bounds.width, height: font.cellHeight + 2)
    }

    func cellRect(column: Int, row: Int, width: Int = 1) -> NSRect {
        NSRect(
            x: origin.x + CGFloat(column) * font.cellWidth, y: origin.y + CGFloat(row) * font.cellHeight,
            width: font.cellWidth * CGFloat(width), height: font.cellHeight)
    }

    var gridSize: (columns: UInt16, rows: UInt16) {
        let width = bounds.width - Self.padding.width * 2
        let height = bounds.height - Self.padding.height * 2
        let columns = max(Int(width / font.cellWidth), 2)
        let rows = max(Int(height / font.cellHeight), 1)
        return (UInt16(min(columns, Int(UInt16.max))), UInt16(min(rows, Int(UInt16.max))))
    }

    var sessionGrid: SessionGrid {
        let size = gridSize
        let scale = window?.backingScaleFactor ?? 2
        return SessionGrid(
            columns: size.columns, rows: size.rows, cellWidthPixels: UInt32((font.cellWidth * scale).rounded()),
            cellHeightPixels: UInt32((font.cellHeight * scale).rounded()),
            widthPixels: UInt16(clamping: Int(bounds.width * scale)),
            heightPixels: UInt16(clamping: Int(bounds.height * scale)))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard inLiveResize else {
            updateGrid()
            return
        }
        guard !liveResizeScheduled else { return }
        liveResizeScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.liveResizeInterval) { [weak self] in
            guard let self else { return }
            self.liveResizeScheduled = false
            self.updateGrid()
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        updateGrid()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let scale = window?.backingScaleFactor else { return }
        layer?.contentsScale = scale
        if font.scale != scale || font.family != config.fontFamily {
            font = VTFont(family: config.fontFamily, size: font.size, scale: scale)
        }
        updateGrid()
        needsDisplay = true
    }

    func applyFont(size: CGFloat) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        font = VTFont(family: config.fontFamily, size: size, scale: scale)
        updateGrid()
        needsDisplay = true
    }

    private func updateGrid() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let grid = sessionGrid
        let pixels = terminal.cellPixels
        guard
            grid.columns != terminal.columns || grid.rows != terminal.rows
                || grid.cellWidthPixels != pixels.width || grid.cellHeightPixels != pixels.height
        else { return }
        session.resize(grid)
    }

    func adjustFontSize(by delta: CGFloat) {
        let size = min(max(font.size + delta, VTFont.minimumSize), VTFont.maximumSize)
        applyFont(size: size)
    }

    func resetFontSize() {
        applyFont(size: CGFloat(config.fontSize))
    }
}
