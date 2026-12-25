import Foundation
internal import GhosttyVt
import TerminalCore

struct VTColor: Hashable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ rgb: GhosttyColorRgb) {
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    init(_ color: HexColor) {
        self.init(
            red: UInt8((color.hex >> 16) & 0xFF), green: UInt8((color.hex >> 8) & 0xFF), blue: UInt8(color.hex & 0xFF))
    }

    var packed: UInt32 { UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue) }
}

struct VTCellAttributes: OptionSet, Hashable {
    let rawValue: UInt16

    static let bold = VTCellAttributes(rawValue: 1 << 0)
    static let italic = VTCellAttributes(rawValue: 1 << 1)
    static let faint = VTCellAttributes(rawValue: 1 << 2)
    static let underline = VTCellAttributes(rawValue: 1 << 3)
    static let strikethrough = VTCellAttributes(rawValue: 1 << 4)
    static let invisible = VTCellAttributes(rawValue: 1 << 5)
    static let wide = VTCellAttributes(rawValue: 1 << 6)
    static let spacer = VTCellAttributes(rawValue: 1 << 7)
    static let selected = VTCellAttributes(rawValue: 1 << 8)
}

struct VTCell: Equatable {
    var text: String
    var foreground: VTColor
    var background: VTColor?
    var attributes: VTCellAttributes

    static func blank(_ foreground: VTColor) -> VTCell {
        VTCell(text: "", foreground: foreground, background: nil, attributes: [])
    }
}

enum VTCursorShape: Equatable {
    case bar
    case block
    case underline
    case hollowBlock
}

struct VTCursor: Equatable {
    var column: Int
    var row: Int
    var visible: Bool
    var blinking: Bool
    var shape: VTCursorShape

    static let hidden = VTCursor(column: 0, row: 0, visible: false, blinking: false, shape: .bar)
}

enum VTDirtyRows: Equatable {
    case none
    case rows([Int])
    case all
}

struct VTFrame {
    var columns = 0
    var rows: [[VTCell]] = []
    var wrapsIntoNextRow: [Bool] = []
    var cursor = VTCursor.hidden
    var foreground = VTColor(red: 0xD8, green: 0xDC, blue: 0xE4)
    var background = VTColor(red: 0x15, green: 0x17, blue: 0x1C)
    var cursorColor = VTColor(red: 0x7F, green: 0xB4, blue: 0xFF)
}

final class VTFrameReader {
    private var state: GhosttyRenderState?
    private var rowIterator: GhosttyRenderStateRowIterator?
    private var rowCells: GhosttyRenderStateRowCells?
    private var codepoints = [UInt32](repeating: 0, count: 32)

    init?() {
        guard ghostty_render_state_new(nil, &state) == GHOSTTY_SUCCESS,
            ghostty_render_state_row_iterator_new(nil, &rowIterator) == GHOSTTY_SUCCESS,
            ghostty_render_state_row_cells_new(nil, &rowCells) == GHOSTTY_SUCCESS
        else { return nil }
    }

    deinit {
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(state)
    }

    func update(from terminal: VTTerminal, into frame: inout VTFrame) -> VTDirtyRows {
        guard let state else { return .none }
        let updated = terminal.withLock { ghostty_render_state_update(state, $0) == GHOSTTY_SUCCESS }
        guard updated else { return .none }

        var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty)
        var columns: UInt16 = 0
        var rowCount: UInt16 = 0
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLS, &columns)
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROWS, &rowCount)

        let colorsChanged = readColors(into: &frame)
        frame.cursor = readCursor()

        let geometryChanged = frame.columns != Int(columns) || frame.rows.count != Int(rowCount)
        if geometryChanged {
            frame.columns = Int(columns)
            frame.rows = Array(
                repeating: Array(repeating: VTCell.blank(frame.foreground), count: Int(columns)), count: Int(rowCount))
            frame.wrapsIntoNextRow = Array(repeating: false, count: Int(rowCount))
        }

        let readAll = geometryChanged || colorsChanged || dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL
        guard readAll || dirty != GHOSTTY_RENDER_STATE_DIRTY_FALSE else { return .none }
        guard ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowIterator) == GHOSTTY_SUCCESS
        else { return .none }

        var changed: [Int] = []
        if readAll {
            var y = 0
            while ghostty_render_state_row_iterator_next(rowIterator), y < frame.rows.count {
                frame.rows[y] = readRow(columns: Int(columns), frame: frame)
                frame.wrapsIntoNextRow[y] = readWrap()
                y += 1
            }
        } else {
            var y: UInt16 = 0
            while ghostty_render_state_row_iterator_next_dirty(rowIterator, &y) {
                guard Int(y) < frame.rows.count else { continue }
                frame.rows[Int(y)] = readRow(columns: Int(columns), frame: frame)
                frame.wrapsIntoNextRow[Int(y)] = readWrap()
                changed.append(Int(y))
            }
        }
        _ = ghostty_render_state_clean(state)
        return readAll ? .all : .rows(changed)
    }

    private func readColors(into frame: inout VTFrame) -> Bool {
        var colors = GhosttyRenderStateColors()
        colors.size = MemoryLayout<GhosttyRenderStateColors>.size
        guard ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &colors) == GHOSTTY_SUCCESS else {
            return false
        }
        let foreground = VTColor(colors.foreground)
        let background = VTColor(colors.background)
        let cursorColor = colors.cursor_has_value ? VTColor(colors.cursor) : frame.cursorColor
        let changed = foreground != frame.foreground || background != frame.background
        frame.foreground = foreground
        frame.background = background
        frame.cursorColor = cursorColor
        return changed
    }

    private func readCursor() -> VTCursor {
        var cursor = GhosttyRenderStateCursor()
        cursor.size = MemoryLayout<GhosttyRenderStateCursor>.size
        guard ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor) == GHOSTTY_SUCCESS,
            cursor.viewport_has_value
        else { return .hidden }
        let shape: VTCursorShape
        switch cursor.visual_style {
        case GHOSTTY_CURSOR_STYLE_BLOCK: shape = .block
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: shape = .underline
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: shape = .hollowBlock
        default: shape = .bar
        }
        let column = Int(cursor.viewport_x) - (cursor.wide_tail ? 1 : 0)
        return VTCursor(
            column: max(column, 0), row: Int(cursor.viewport_y), visible: cursor.visible, blinking: cursor.blinking,
            shape: shape)
    }

    private func readWrap() -> Bool {
        var raw: GhosttyRow = 0
        guard ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw) == GHOSTTY_SUCCESS
        else { return false }
        var wraps = false
        _ = ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
        return wraps
    }

    private func readRow(columns: Int, frame: VTFrame) -> [VTCell] {
        var cells: [VTCell] = []
        cells.reserveCapacity(columns)
        guard
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &rowCells)
                == GHOSTTY_SUCCESS
        else { return Array(repeating: .blank(frame.foreground), count: columns) }

        var selection = GhosttyRenderStateRowSelection()
        selection.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
        let selected: ClosedRange<Int>? =
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selection)
                == GHOSTTY_SUCCESS ? Int(selection.start_x)...Int(selection.end_x) : nil

        while cells.count < columns, ghostty_render_state_row_cells_next(rowCells) {
            var cell = readCell(frame: frame)
            if let selected, selected.contains(cells.count) { cell.attributes.insert(.selected) }
            cells.append(cell)
        }
        while cells.count < columns { cells.append(.blank(frame.foreground)) }
        return cells
    }

    private func readCell(frame: VTFrame) -> VTCell {
        var attributes: VTCellAttributes = []

        var raw: GhosttyCell = 0
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)
            == GHOSTTY_SUCCESS
        {
            var wide = GHOSTTY_CELL_WIDE_NARROW
            _ = ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
            if wide == GHOSTTY_CELL_WIDE_WIDE { attributes.insert(.wide) }
            if wide == GHOSTTY_CELL_WIDE_SPACER_TAIL || wide == GHOSTTY_CELL_WIDE_SPACER_HEAD {
                attributes.insert(.spacer)
            }
        }

        var foreground = frame.foreground
        var rgb = GhosttyColorRgb()
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &rgb)
            == GHOSTTY_SUCCESS
        {
            foreground = VTColor(rgb)
        }
        var background: VTColor?
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &rgb)
            == GHOSTTY_SUCCESS
        {
            background = VTColor(rgb)
        }

        var styled = false
        _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &styled)
        if styled {
            var style = GhosttyStyle()
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style)
                == GHOSTTY_SUCCESS
            {
                let flags = UInt32(style.flags)
                if flags & (1 << 0) != 0 { attributes.insert(.bold) }
                if flags & (1 << 1) != 0 { attributes.insert(.italic) }
                if flags & (1 << 2) != 0 { attributes.insert(.faint) }
                if flags & (1 << 5) != 0 { attributes.insert(.invisible) }
                if flags & (1 << 6) != 0 { attributes.insert(.strikethrough) }
                if (flags >> 8) & 0x7 != 0 { attributes.insert(.underline) }
                if flags & (1 << 4) != 0 {
                    let swapped = foreground
                    foreground = background ?? frame.background
                    background = swapped
                }
            }
        }

        return VTCell(text: readText(), foreground: foreground, background: background, attributes: attributes)
    }

    private func readText() -> String {
        var length: UInt32 = 0
        _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_LEN, &length)
        guard length > 0 else { return "" }
        if Int(length) > codepoints.count { codepoints = [UInt32](repeating: 0, count: Int(length)) }
        let count = codepoints.withUnsafeMutableBufferPointer { storage -> Int in
            var buffer = GhosttyCodepointBuffer(ptr: storage.baseAddress, cap: storage.count, len: 0)
            _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &buffer)
            return min(buffer.len, storage.count)
        }
        if count == 1, let scalar = Unicode.Scalar(codepoints[0]) { return String(Character(scalar)) }
        var text = String.UnicodeScalarView()
        for index in 0..<count {
            if let scalar = Unicode.Scalar(codepoints[index]) { text.append(scalar) }
        }
        return String(text)
    }
}
