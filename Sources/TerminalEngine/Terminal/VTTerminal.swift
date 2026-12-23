import Foundation
import TerminalCore
internal import GhosttyVt

final class VTTerminal {
    static let scrollbackByteLimit = 128 * 1024 * 1024

    let handle: GhosttyTerminal
    private let lock = NSLock()

    private(set) var onWritePty: ((UnsafeRawBufferPointer) -> Void)?
    var onTitleChanged: ((String) -> Void)?
    var onWorkingDirectoryChanged: ((String) -> Void)?
    var onBell: (() -> Void)?
    var onClipboardWrite: ((String) -> Void)?
    var onClipboardRead: (() -> String?)?
    var onRenderHoldEnded: (() -> Void)?
    let blockRecorder = VTBlockRecorder()

    private(set) var columns: UInt16
    private(set) var rows: UInt16
    private var cellWidthPixels: UInt32 = 1
    private var cellHeightPixels: UInt32 = 1
    private var resolvedAlternateScreen = false
    private var renderHeldSince: Date?
    private var lastTitle: String?

    init?(
        columns: UInt16, rows: UInt16, scrollbackLines: Int, palette: ThemePalette, cursorStyle: CursorStyle,
        cursorBlink: Bool
    ) {
        var terminal: GhosttyTerminal?
        guard ghostty_terminal_new(nil, &terminal, columns, rows) == GHOSTTY_SUCCESS, let terminal else { return nil }
        handle = terminal
        self.columns = columns
        self.rows = rows
        configurePalette(palette)
        configure(scrollbackLines: scrollbackLines, cursorStyle: cursorStyle, cursorBlink: cursorBlink)
        installCallbacks()
    }

    deinit { ghostty_terminal_free(handle) }

    @discardableResult
    func withLock<Result>(_ body: (GhosttyTerminal) -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body(handle)
    }

    func feed(_ bytes: UnsafeRawBufferPointer) {
        guard let base = bytes.baseAddress else { return }
        withLock { ghostty_terminal_vt_write($0, base.assumingMemoryBound(to: UInt8.self), bytes.count) }
    }

    func setWritePty(_ handler: ((UnsafeRawBufferPointer) -> Void)?) {
        withLock { _ in onWritePty = handler }
    }

    func apply(scrollbackLines: Int, cursorStyle: CursorStyle, cursorBlink: Bool) {
        withLock { _ in configure(scrollbackLines: scrollbackLines, cursorStyle: cursorStyle, cursorBlink: cursorBlink)
        }
    }

    var renderHoldStart: Date? { withLock { _ in renderHeldSince } }

    var cellPixels: (width: UInt32, height: UInt32) { withLock { _ in (cellWidthPixels, cellHeightPixels) } }

    func resize(columns: UInt16, rows: UInt16, cellWidthPixels: UInt32, cellHeightPixels: UInt32) {
        withLock {
            self.columns = columns
            self.rows = rows
            self.cellWidthPixels = cellWidthPixels
            self.cellHeightPixels = cellHeightPixels
            _ = ghostty_terminal_resize($0, columns, rows, cellWidthPixels, cellHeightPixels)
        }
    }

    func mode(_ value: UInt16) -> Bool {
        withLock { terminal in
            var query = GhosttyTerminalModeConfig(mode: ghostty_mode_new(value, false), value: false)
            return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MODE, &query) == GHOSTTY_SUCCESS && query.value
        }
    }

    func flag(_ data: GhosttyTerminalData) -> Bool {
        withLock { terminal in
            var value = false
            return ghostty_terminal_get(terminal, data, &value) == GHOSTTY_SUCCESS && value
        }
    }

    var tracksMouse: Bool {
        withLock { terminal in
            var mode = GHOSTTY_MOUSE_TRACKING_NONE
            _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &mode)
            return mode != GHOSTTY_MOUSE_TRACKING_NONE
        }
    }

    var isAlternateScreen: Bool {
        withLock { terminal in
            var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY
            _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)
            return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
        }
    }

    var isCursorAtPrompt: Bool { flag(GHOSTTY_TERMINAL_DATA_CURSOR_AT_PROMPT) }

    var scrollbar: VTScrollbar {
        withLock { terminal in
            var value = GhosttyTerminalScrollbar()
            guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &value) == GHOSTTY_SUCCESS else {
                return VTScrollbar(total: 0, offset: 0, length: 0)
            }
            return VTScrollbar(total: Int(value.total), offset: Int(value.offset), length: Int(value.len))
        }
    }

    func hyperlink(column: Int, row: Int) -> String? {
        withLock { terminal -> String? in
            var ref = GhosttyGridRef()
            var point = GhosttyPoint()
            point.tag = GHOSTTY_POINT_TAG_VIEWPORT
            point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: column), y: UInt32(clamping: row))
            guard ghostty_terminal_grid_ref(terminal, point, &ref) == GHOSTTY_SUCCESS else { return nil }
            var length = 0
            guard ghostty_grid_ref_hyperlink_uri(&ref, nil, 0, &length) == GHOSTTY_OUT_OF_SPACE, length > 0 else {
                return nil
            }
            var buffer = [UInt8](repeating: 0, count: length)
            guard ghostty_grid_ref_hyperlink_uri(&ref, &buffer, buffer.count, &length) == GHOSTTY_SUCCESS else {
                return nil
            }
            return String(decoding: buffer.prefix(length), as: UTF8.self)
        }
    }

    struct BlockState {
        let version: Int
        let blocks: [VTBlock]
        let isAlternateScreen: Bool
        let isCursorAtPrompt: Bool
    }

    func blockState(unlessVersion known: Int?) -> BlockState? {
        withLock { terminal -> BlockState? in
            let isAlternateScreen = VTBlockRecorder.isAlternateScreen(terminal)
            if let known, known == blockRecorder.version, isAlternateScreen == resolvedAlternateScreen { return nil }
            resolvedAlternateScreen = isAlternateScreen
            let blocks = blockRecorder.resolve(terminal: terminal)
            var atPrompt = false
            _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_AT_PROMPT, &atPrompt)
            return BlockState(
                version: blockRecorder.version, blocks: blocks,
                isAlternateScreen: isAlternateScreen, isCursorAtPrompt: atPrompt)
        }
    }

    func blocks() -> [VTBlock] {
        withLock { blockRecorder.resolve(terminal: $0) }
    }

    func blockOutput(id: Int, untilRow endRow: Int) -> String? {
        withLock { blockRecorder.output(of: id, until: endRow, terminal: $0) }
    }

    func blockCommand(id: Int) -> String? {
        withLock { _ in blockRecorder.command(of: id) }
    }

    func scrollViewport(by rows: Int) {
        guard rows != 0 else { return }
        withLock { terminal in
            var behavior = GhosttyTerminalScrollViewport()
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA
            behavior.value.delta = rows
            _ = ghostty_terminal_scroll_viewport(terminal, behavior)
        }
    }

    func scrollViewport(toRow row: Int) {
        withLock { terminal in
            var behavior = GhosttyTerminalScrollViewport()
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW
            behavior.value.row = max(row, 0)
            _ = ghostty_terminal_scroll_viewport(terminal, behavior)
        }
    }

    func scrollToBottom() {
        withLock { terminal in
            var active = true
            _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_VIEWPORT_ACTIVE, &active)
            guard !active else { return }
            var behavior = GhosttyTerminalScrollViewport()
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
            _ = ghostty_terminal_scroll_viewport(terminal, behavior)
        }
    }

    private func configure(scrollbackLines: Int, cursorStyle: CursorStyle, cursorBlink: Bool) {
        var lines = max(scrollbackLines, 0)
        var bytes = lines == 0 ? 0 : Self.scrollbackByteLimit
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &lines)

        var style = cursorStyle.ghostty
        var blink = cursorBlink
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_STYLE, &style)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_BLINK, &blink)
    }

    func apply(palette: ThemePalette) {
        withLock { _ in configurePalette(palette) }
    }

    private func configurePalette(_ palette: ThemePalette) {
        var foreground = palette.foreground.rgb
        var background = palette.background.rgb
        var cursor = palette.cursor.rgb
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cursor)

        var colors = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256)
        _ = colors.withUnsafeMutableBytes {
            ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_COLOR_PALETTE_DEFAULT, $0.baseAddress)
        }
        for (index, color) in palette.ansi.prefix(colors.count).enumerated() { colors[index] = color.rgb }
        _ = colors.withUnsafeBytes { ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, $0.baseAddress) }
    }

    private func installCallbacks() {
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())

        let writePty: GhosttyTerminalWritePtyFn = { _, userdata, data, length in
            guard let terminal = VTTerminal.from(userdata), let data else { return }
            terminal.onWritePty?(UnsafeRawBufferPointer(start: data, count: length))
        }
        let bell: GhosttyTerminalBellFn = { _, userdata in
            VTTerminal.from(userdata)?.onBell?()
        }
        let titleChanged: GhosttyTerminalTitleChangedFn = { handle, userdata in
            guard let terminal = VTTerminal.from(userdata), let handle else { return }
            let title = VTTerminal.string(handle, GHOSTTY_TERMINAL_DATA_TITLE)
            guard title != terminal.lastTitle else { return }
            terminal.lastTitle = title
            terminal.onTitleChanged?(title)
        }
        let pwdChanged: GhosttyTerminalPwdChangedFn = { handle, userdata in
            guard let terminal = VTTerminal.from(userdata), let handle else { return }
            terminal.onWorkingDirectoryChanged?(VTTerminal.string(handle, GHOSTTY_TERMINAL_DATA_PWD))
        }
        let size: GhosttyTerminalSizeFn = { _, userdata, out in
            guard let terminal = VTTerminal.from(userdata), let out else { return false }
            out.pointee = GhosttySizeReportSize(
                rows: terminal.rows, columns: terminal.columns, cell_width: terminal.cellWidthPixels,
                cell_height: terminal.cellHeightPixels)
            return true
        }
        let clipboardWrite: GhosttyTerminalClipboardWriteFn = { _, userdata, request in
            guard let request else { return }
            let terminal = VTTerminal.from(userdata)
            var result = GHOSTTY_CLIPBOARD_WRITE_RESULT_UNSUPPORTED
            let write = request.pointee
            for index in 0..<write.contents_len {
                let content = write.contents[index]
                guard VTTerminal.text(content.mime).hasPrefix("text/plain") else { continue }
                terminal?.onClipboardWrite?(VTTerminal.text(content.data))
                result = GHOSTTY_CLIPBOARD_WRITE_RESULT_SUCCESS
                break
            }
            var reply = GhosttyClipboardWriteReply()
            reply.size = MemoryLayout<GhosttyClipboardWriteReply>.size
            reply.result = result
            write.reply?(request, &reply)
        }

        set(GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(writePty, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(bell, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, unsafeBitCast(titleChanged, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_PWD_CHANGED, unsafeBitCast(pwdChanged, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_SIZE, unsafeBitCast(size, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE, unsafeBitCast(clipboardWrite, to: UnsafeRawPointer.self))

        let clipboardRead: GhosttyTerminalClipboardReadFn = { _, userdata, request in
            guard let request else { return }
            var reply = GhosttyClipboardReadReply()
            reply.size = MemoryLayout<GhosttyClipboardReadReply>.size
            guard let text = VTTerminal.from(userdata)?.onClipboardRead?() else {
                reply.result = GHOSTTY_CLIPBOARD_READ_RESULT_DENIED
                request.pointee.reply?(request, &reply)
                return
            }
            let mime = Array("text/plain".utf8)
            let data = Array(text.utf8)
            mime.withUnsafeBufferPointer { mimePointer in
                data.withUnsafeBufferPointer { dataPointer in
                    var content = GhosttyClipboardContent(
                        mime: GhosttyString(ptr: mimePointer.baseAddress, len: mimePointer.count),
                        data: GhosttyString(ptr: dataPointer.baseAddress, len: dataPointer.count))
                    withUnsafePointer(to: &content) { contentPointer in
                        reply.result = GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS
                        reply.contents = contentPointer
                        reply.contents_len = 1
                        request.pointee.reply?(request, &reply)
                    }
                }
            }
        }
        set(GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ, unsafeBitCast(clipboardRead, to: UnsafeRawPointer.self))

        let semanticPrompt: GhosttyTerminalSemanticPromptFn = { handle, userdata, event in
            guard let handle, let event else { return }
            VTTerminal.from(userdata)?.blockRecorder.handle(event.pointee, terminal: handle, now: Date())
        }
        let reset: GhosttyTerminalResetFn = { _, userdata in
            VTTerminal.from(userdata)?.blockRecorder.reset()
        }
        let renderHold: GhosttyTerminalRenderHoldFn = { _, userdata, held in
            guard let terminal = VTTerminal.from(userdata) else { return }
            terminal.renderHeldSince = held ? Date() : nil
            if !held { terminal.onRenderHoldEnded?() }
        }
        set(GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(renderHold, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, unsafeBitCast(semanticPrompt, to: UnsafeRawPointer.self))
        set(GHOSTTY_TERMINAL_OPT_RESET, unsafeBitCast(reset, to: UnsafeRawPointer.self))
    }

    private func set(_ option: GhosttyTerminalOption, _ value: UnsafeRawPointer) {
        _ = ghostty_terminal_set(handle, option, value)
    }

    private static func from(_ userdata: UnsafeMutableRawPointer?) -> VTTerminal? {
        guard let userdata else { return nil }
        return Unmanaged<VTTerminal>.fromOpaque(userdata).takeUnretainedValue()
    }

    static func string(_ handle: GhosttyTerminal, _ data: GhosttyTerminalData) -> String {
        var value = GhosttyString()
        guard ghostty_terminal_get(handle, data, &value) == GHOSTTY_SUCCESS else { return "" }
        return text(value)
    }

    static func format(_ selection: GhosttySelection, terminal: GhosttyTerminal) -> String? {
        var selection = selection
        var formatter: GhosttyFormatter?
        guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS, let formatter else {
            return nil
        }
        defer { ghostty_formatter_free(formatter) }
        var emit = GHOSTTY_FORMATTER_FORMAT_PLAIN
        var trim = true
        _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &emit)
        _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_TRIM, &trim)
        _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection)
        var pointer: UnsafeMutablePointer<UInt8>?
        var length = 0
        guard ghostty_formatter_format_alloc(formatter, nil, &pointer, &length) == GHOSTTY_SUCCESS, let pointer else {
            return nil
        }
        defer { ghostty_free(nil, pointer, length) }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: length), as: UTF8.self)
    }

    static func text(_ value: GhosttyString) -> String {
        guard let pointer = value.ptr, value.len > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: value.len), as: UTF8.self)
    }
}

extension HexColor {
    var rgb: GhosttyColorRgb {
        GhosttyColorRgb(r: UInt8((hex >> 16) & 0xFF), g: UInt8((hex >> 8) & 0xFF), b: UInt8(hex & 0xFF))
    }
}

extension CursorStyle {
    var ghostty: GhosttyCursorStyle {
        switch self {
        case .bar: return GHOSTTY_CURSOR_STYLE_BAR
        case .block: return GHOSTTY_CURSOR_STYLE_BLOCK
        case .underline: return GHOSTTY_CURSOR_STYLE_UNDERLINE
        }
    }
}

struct VTScrollbar: Equatable {
    let total: Int
    let offset: Int
    let length: Int

    var isScrolledBack: Bool { total > length && offset + length < total }
}
