import AppKit
import CoreText

extension VTSurfaceView {
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let interval = Self.signposter.beginInterval("draw")
        defer { Self.signposter.endInterval("draw", interval) }
        context.setFillColor(color(frameState.background))
        context.fill(dirtyRect)
        guard !frameState.rows.isEmpty else { return }

        let first = max(Int(((dirtyRect.minY - origin.y) / font.cellHeight).rounded(.down)), 0)
        let last = min(Int(((dirtyRect.maxY - origin.y) / font.cellHeight).rounded(.up)), frameState.rows.count - 1)
        guard first <= last else { return }

        for row in first...last { drawBackgrounds(row: row, in: context) }
        drawBlockTints(in: context, rows: first...last)
        drawFindHighlights(in: context, rows: first...last)
        for row in first...last { drawText(row: row, in: context) }
        if (first...last).contains(frameState.cursor.row) {
            drawCursor(in: context)
            drawMarkedText(in: context)
        }
        drawBlockChrome(in: context, rows: first...last)
        drawScrollbar(in: context, dirtyRect: dirtyRect)
    }

    private func drawScrollbar(in context: CGContext, dirtyRect: NSRect) {
        let geometry = scrollbarGeometry
        let active = scrollbarHovered || scrollbarGrab != nil
        guard geometry.isScrollable, dirtyRect.intersects(scrollbarTrack),
            active || scrollbar.isScrolledBack || Date() < scrollbarVisibleUntil
        else { return }
        let width = active ? Self.scrollbarHoverWidth : Self.scrollbarWidth
        let foreground = color(frameState.foreground)
        if active {
            let track = CGRect(
                x: bounds.maxX - width - 3, y: VTScrollbarGeometry.inset, width: width,
                height: geometry.trackHeight)
            context.setFillColor(foreground.copy(alpha: 0.08) ?? foreground)
            context.addPath(CGPath(roundedRect: track, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
            context.fillPath()
        }
        let thumb = CGRect(
            x: bounds.maxX - width - 3, y: geometry.thumbTop, width: width, height: geometry.thumbHeight)
        context.setFillColor(foreground.copy(alpha: active ? 0.55 : 0.35) ?? foreground)
        context.addPath(CGPath(roundedRect: thumb, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        context.fillPath()
    }

    private func drawMarkedText(in context: CGContext) {
        guard markedText.length > 0 else { return }
        let cursor = frameState.cursor
        let width = max(Int(markedText.string.count), 1)
        let rect = cellRect(column: cursor.column, row: cursor.row, width: width)
        context.setFillColor(color(frameState.background))
        context.fill(rect)
        context.saveGState()
        context.translateBy(x: 0, y: rect.minY + font.baseline)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        drawComplex(
            markedText.string, font: font.regular, color: color(frameState.foreground), x: rect.minX, in: context)
        context.restoreGState()
        context.setFillColor(color(frameState.cursorColor))
        context.fill(CGRect(x: rect.minX, y: rect.maxY - font.strokeWidth, width: rect.width, height: font.strokeWidth))
    }

    func color(_ value: VTColor, faint: Bool = false) -> CGColor {
        let key = value.packed | (faint ? 1 << 24 : 0)
        if let cached = colorCache[key] { return cached }
        if colorCache.count >= Self.colorCacheLimit { colorCache.removeAll(keepingCapacity: true) }
        let created = CGColor(
            srgbRed: CGFloat(value.red) / 255, green: CGFloat(value.green) / 255, blue: CGFloat(value.blue) / 255,
            alpha: faint ? 0.55 : 1)
        colorCache[key] = created
        return created
    }

    private var selectionColor: VTColor {
        VTColor(
            red: UInt8((palette.selection.hex >> 16) & 0xFF), green: UInt8((palette.selection.hex >> 8) & 0xFF),
            blue: UInt8(palette.selection.hex & 0xFF))
    }

    private func background(of cell: VTCell) -> VTColor? {
        cell.attributes.contains(.selected) ? selectionColor : cell.background
    }

    private func drawBackgrounds(row: Int, in context: CGContext) {
        let cells = frameState.rows[row]
        var column = 0
        while column < cells.count {
            guard let fill = background(of: cells[column]) else {
                column += 1
                continue
            }
            var end = column + 1
            while end < cells.count, background(of: cells[end]) == fill { end += 1 }
            context.setFillColor(color(fill))
            context.fill(cellRect(column: column, row: row, width: end - column))
            column = end
        }
    }

    private func drawText(row: Int, in context: CGContext) {
        let cells = frameState.rows[row]
        let baselineY = origin.y + CGFloat(row) * font.cellHeight + font.baseline
        context.saveGState()
        context.translateBy(x: 0, y: baselineY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity

        var batch = GlyphBatch()
        for (column, cell) in cells.enumerated() {
            guard isDrawable(cell), VTBoxDrawing.glyph(for: cell.text) == nil else { continue }
            let cellFont = font.font(for: cell.attributes)
            let fill = color(cell.foreground, faint: cell.attributes.contains(.faint))
            let x = origin.x + CGFloat(column) * font.cellWidth
            if let glyph = simpleGlyph(for: cell.text, in: cellFont) {
                if !batch.accepts(font: cellFont, color: fill) {
                    batch.flush(in: context)
                    batch.begin(font: cellFont, color: fill)
                }
                batch.append(glyph, at: x)
            } else {
                batch.flush(in: context)
                drawComplex(cell.text, font: cellFont, color: fill, x: x, in: context)
            }
        }
        batch.flush(in: context)
        context.restoreGState()

        let scale = window?.backingScaleFactor ?? 2
        let light = max((font.strokeWidth * scale).rounded() / scale, 1 / scale)
        for (column, cell) in cells.enumerated() where isDrawable(cell) {
            if let box = VTBoxDrawing.glyph(for: cell.text) {
                VTBoxDrawing.draw(
                    box, in: cellRect(column: column, row: row), light: light,
                    color: color(cell.foreground, faint: cell.attributes.contains(.faint)), context: context)
            }
            drawDecorations(cell, column: column, row: row, in: context)
        }
    }

    private func isDrawable(_ cell: VTCell) -> Bool {
        !cell.text.isEmpty && cell.text != " " && !cell.attributes.contains(.spacer)
            && !cell.attributes.contains(.invisible)
    }

    private func simpleGlyph(for text: String, in font: CTFont) -> CGGlyph? {
        let units = text.utf16
        guard units.count == 1, var character = units.first else { return nil }
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), glyph != 0 else { return nil }
        return glyph
    }

    private func drawComplex(_ text: String, font: CTFont, color: CGColor, x: CGFloat, in context: CGContext) {
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ])
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: x, y: 0)
        CTLineDraw(line, context)
        context.textPosition = .zero
    }

    private func drawDecorations(_ cell: VTCell, column: Int, row: Int, in context: CGContext) {
        guard cell.attributes.contains(.underline) || cell.attributes.contains(.strikethrough) else { return }
        let rect = cellRect(column: column, row: row, width: cell.attributes.contains(.wide) ? 2 : 1)
        context.setFillColor(color(cell.foreground, faint: cell.attributes.contains(.faint)))
        if cell.attributes.contains(.underline) {
            let y = rect.minY + font.baseline + font.underlineOffset
            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: font.strokeWidth))
        }
        if cell.attributes.contains(.strikethrough) {
            let y = rect.minY + font.baseline - CTFontGetXHeight(font.regular) / 2
            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: font.strokeWidth))
        }
    }

    private func drawCursor(in context: CGContext) {
        let cursor = frameState.cursor
        guard cursor.visible, !inputEditorActive, markedText.length == 0, cursor.row < frameState.rows.count,
            cursor.column < frameState.columns
        else { return }
        if focused, cursor.blinking, config.cursorBlink, !blinkVisible { return }

        let cell = frameState.rows[cursor.row][cursor.column]
        let rect = cellRect(column: cursor.column, row: cursor.row, width: cell.attributes.contains(.wide) ? 2 : 1)
        let scale = window?.backingScaleFactor ?? 2
        let stroke = max(1.5, 2 / scale * 1.5)
        context.setFillColor(color(frameState.cursorColor))

        let shape = focused ? cursor.shape : .hollowBlock
        switch shape {
        case .bar:
            context.fill(CGRect(x: rect.minX, y: rect.minY, width: stroke, height: rect.height))
        case .underline:
            context.fill(CGRect(x: rect.minX, y: rect.maxY - stroke, width: rect.width, height: stroke))
        case .hollowBlock:
            context.setStrokeColor(color(frameState.cursorColor))
            context.setLineWidth(1)
            context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
        case .block:
            context.fill(rect)
            guard isDrawable(cell) else { return }
            context.saveGState()
            context.translateBy(x: 0, y: rect.minY + font.baseline)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            drawComplex(
                cell.text, font: font.font(for: cell.attributes), color: color(frameState.background), x: rect.minX,
                in: context)
            context.restoreGState()
        }
    }
}

private struct GlyphBatch {
    private var font: CTFont?
    private var color: CGColor?
    private var glyphs: [CGGlyph] = []
    private var positions: [CGPoint] = []

    func accepts(font: CTFont, color: CGColor) -> Bool {
        guard let current = self.font, let currentColor = self.color else { return false }
        return current === font && currentColor === color
    }

    mutating func begin(font: CTFont, color: CGColor) {
        self.font = font
        self.color = color
    }

    mutating func append(_ glyph: CGGlyph, at x: CGFloat) {
        glyphs.append(glyph)
        positions.append(CGPoint(x: x, y: 0))
    }

    mutating func flush(in context: CGContext) {
        defer {
            glyphs.removeAll(keepingCapacity: true)
            positions.removeAll(keepingCapacity: true)
        }
        guard let font, let color, !glyphs.isEmpty else { return }
        context.textPosition = .zero
        context.setFillColor(color)
        CTFontDrawGlyphs(font, glyphs, positions, glyphs.count, context)
    }
}
