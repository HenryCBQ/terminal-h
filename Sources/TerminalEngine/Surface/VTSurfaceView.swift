import AppKit
import TerminalCore
internal import GhosttyVt

struct VTSurfaceOptions {
    let config: AppConfig
    let palette: ThemePalette
    let resourcesDirectory: URL?
    let workingDirectory: String?
}

final class VTSurfaceView: NSView, TerminalSurface {
    static let padding = CGSize(width: 12, height: 4)
    static let blinkInterval: TimeInterval = 0.6
    static let scrollbarLinger: TimeInterval = 1.2
    static let scrollbarWidth: CGFloat = 4
    private static let initialGrid = (columns: UInt16(80), rows: UInt16(24))

    weak var delegate: TerminalSurfaceDelegate?

    let terminal: VTTerminal
    let reader: VTFrameReader
    let keyEncoder: VTKeyEncoder
    let mouseEncoder: VTMouseEncoder
    let selectionGesture: VTSelectionGesture
    var frameState = VTFrame()
    var font: VTFont
    var config: AppConfig
    let palette: ThemePalette
    private let launch: ShellLaunch
    private let ioQueue = DispatchQueue(label: "terminal-h.vt.io", qos: .userInteractive)
    private(set) var pty: PseudoTerminal?

    var focused = false
    var blinkVisible = true
    var markedText = NSMutableAttributedString()
    var keyTextAccumulator: [String]?
    var scrollRemainder: CGFloat = 0
    var pressedCell: VTCellPosition?
    var pointerOverLink = false
    var scrollbar = VTScrollbar(total: 0, offset: 0, length: 0)
    var scrollbarVisibleUntil = Date.distantPast
    var blockSpans: [VTBlockSpan] = []
    var selectedBlockID: Int?
    var hoveredBlockID: Int?
    var flashedBlockID: Int?
    var lastBlockVersion = -1
    var colorCache: [UInt32: CGColor] = [:]
    private var blinkTimer: Timer?
    private var closed = false
    private let refreshLock = NSLock()
    private var refreshPending = false

    init(options: VTSurfaceOptions) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard
            let terminal = VTTerminal(
                columns: Self.initialGrid.columns, rows: Self.initialGrid.rows,
                scrollbackLines: options.config.scrollback, palette: options.palette,
                cursorStyle: options.config.cursorStyle, cursorBlink: options.config.cursorBlink),
            let reader = VTFrameReader(),
            let keyEncoder = VTKeyEncoder(),
            let mouseEncoder = VTMouseEncoder(),
            let selectionGesture = VTSelectionGesture()
        else { fatalError("libghostty-vt could not allocate a terminal") }
        self.terminal = terminal
        self.reader = reader
        self.keyEncoder = keyEncoder
        self.mouseEncoder = mouseEncoder
        self.selectionGesture = selectionGesture
        config = options.config
        palette = options.palette
        font = VTFont(family: options.config.fontFamily, size: CGFloat(options.config.fontSize), scale: scale)
        launch = ShellLaunchBuilder.make(
            config: options.config, baseEnvironment: ProcessInfo.processInfo.environment,
            resourcesDirectory: options.resourcesDirectory, workingDirectory: options.workingDirectory,
            userShell: Self.loginShell(), homeDirectory: NSHomeDirectory())
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL, .string])
        wireTerminal()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        blinkTimer?.invalidate()
        selectionGesture.free(terminal: terminal)
        pty?.close()
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    var view: NSView { self }

    func focus() { window?.makeFirstResponder(self) }

    func insert(_ text: String) { writePaste(text) }

    func submit() { write([0x0D]) }

    func perform(_ action: TerminalAction) {
        switch action {
        case .increaseFontSize: adjustFontSize(by: 1)
        case .decreaseFontSize: adjustFontSize(by: -1)
        case .resetFontSize: resetFontSize()
        case .clearScreen: clearScreen()
        case .copy: copy(nil)
        case .paste: paste(nil)
        case .selectAll: selectAll(nil)
        case .previousBlock: moveBlockSelection(forward: false)
        case .nextBlock: moveBlockSelection(forward: true)
        case .copyBlockOutput: copyBlock(command: false, output: true)
        case .copyBlockCommand: copyBlock(command: true, output: false)
        }
    }

    func terminate() {
        closed = true
        blinkTimer?.invalidate()
        pty?.close()
        pty = nil
    }

    func clearScreen() {
        guard !terminal.isAlternateScreen else { return }
        let erase: [UInt8] = Array("\u{1B}[H\u{1B}[2J\u{1B}[3J".utf8)
        erase.withUnsafeBytes { terminal.feed($0) }
        write([0x0C])
        scheduleRefresh()
    }

    func adjustFontSize(by delta: CGFloat) {
        let size = min(max(font.size + delta, VTFont.minimumSize), VTFont.maximumSize)
        applyFont(size: size)
    }

    func resetFontSize() {
        applyFont(size: CGFloat(config.fontSize))
    }

    func apply(_ newConfig: AppConfig) {
        config = newConfig
        applyFont(size: CGFloat(newConfig.fontSize))
    }

    func write(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        pty?.write(bytes)
    }

    func writePaste(_ text: String) {
        guard !text.isEmpty else { return }
        let bracketed = terminal.mode(2004)
        var data = Array(text.utf8)
        var needed = 0
        _ = data.withUnsafeMutableBufferPointer { pointer in
            pointer.withMemoryRebound(to: CChar.self) {
                ghostty_paste_encode($0.baseAddress, $0.count, bracketed, nil, 0, &needed)
            }
        }
        guard needed > 0 else { return }
        var output = [UInt8](repeating: 0, count: needed)
        var written = 0
        let result = data.withUnsafeMutableBufferPointer { pointer in
            pointer.withMemoryRebound(to: CChar.self) { input in
                output.withUnsafeMutableBufferPointer {
                    ghostty_paste_encode(input.baseAddress, input.count, bracketed, $0.baseAddress, $0.count, &written)
                }
            }
        }
        guard result == GHOSTTY_SUCCESS else { return }
        terminal.scrollToBottom()
        write(Array(output.prefix(written)))
        scheduleRefresh()
    }

    func scheduleRefresh() {
        refreshLock.lock()
        let alreadyPending = refreshPending
        refreshPending = true
        refreshLock.unlock()
        guard !alreadyPending else { return }
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    private func refresh() {
        refreshLock.lock()
        refreshPending = false
        refreshLock.unlock()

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
        updateBlocks(force: scrolled || dirty != .none)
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

    var scrollbarTrack: NSRect {
        NSRect(x: bounds.maxX - Self.scrollbarWidth - 2, y: 0, width: Self.scrollbarWidth + 2, height: bounds.height)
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

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateGrid()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let scale = window?.backingScaleFactor else { return }
        layer?.contentsScale = scale
        font = VTFont(family: config.fontFamily, size: font.size, scale: scale)
        updateGrid()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        viewDidChangeBackingProperties()
        startIfNeeded()
    }

    private func applyFont(size: CGFloat) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        font = VTFont(family: config.fontFamily, size: size, scale: scale)
        updateGrid()
        needsDisplay = true
    }

    private func updateGrid() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let size = gridSize
        let scale = window?.backingScaleFactor ?? 2
        let cellWidth = UInt32((font.cellWidth * scale).rounded())
        let cellHeight = UInt32((font.cellHeight * scale).rounded())
        guard size.columns != terminal.columns || size.rows != terminal.rows else { return }
        terminal.resize(
            columns: size.columns, rows: size.rows, cellWidthPixels: cellWidth, cellHeightPixels: cellHeight)
        pty?.resize(
            columns: size.columns, rows: size.rows, widthPixels: UInt16(clamping: Int(bounds.width * scale)),
            heightPixels: UInt16(clamping: Int(bounds.height * scale)))
        scheduleRefresh()
    }

    private func startIfNeeded() {
        guard pty == nil, !closed else { return }
        updateGrid()
        let size = gridSize
        let terminal = terminal
        guard
            let pty = PseudoTerminal(
                launch: launch, columns: size.columns, rows: size.rows, queue: ioQueue,
                onData: { [weak self] bytes in
                    terminal.feed(bytes)
                    self?.scheduleRefresh()
                },
                onExit: { [weak self] in
                    DispatchQueue.main.async { self?.handleExit() }
                })
        else {
            let message = Array("terminal-h: no se pudo iniciar \(launch.path)\r\n".utf8)
            message.withUnsafeBytes { terminal.feed($0) }
            scheduleRefresh()
            return
        }
        self.pty = pty
        pty.start()
    }

    private func handleExit() {
        guard !closed else { return }
        closed = true
        blinkTimer?.invalidate()
        delegate?.terminalSurfaceDidClose(self)
    }

    private func wireTerminal() {
        terminal.onWritePty = { [weak self] bytes in self?.pty?.write(bytes) }
        terminal.onTitleChanged = { [weak self] title in
            DispatchQueue.main.async {
                guard let self else { return }
                self.delegate?.terminalSurface(self, didChangeTitle: title)
            }
        }
        terminal.onWorkingDirectoryChanged = { [weak self] path in
            let resolved = URL(string: path).flatMap { $0.isFileURL ? $0.path : nil } ?? path
            DispatchQueue.main.async {
                guard let self else { return }
                self.delegate?.terminalSurface(self, didChangeWorkingDirectory: resolved)
            }
        }
        terminal.onClipboardRead = { NSPasteboard.general.string(forType: .string) }
        terminal.onBell = { [weak self] in
            DispatchQueue.main.async {
                guard let self, let window = self.window, !(NSApp.isActive && window.isKeyWindow) else { return }
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
        terminal.onClipboardWrite = { text in
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }

    func setFocused(_ value: Bool) {
        guard focused != value else { return }
        focused = value
        if terminal.mode(1004) {
            var buffer = [UInt8](repeating: 0, count: 8)
            var written = 0
            let event = value ? GHOSTTY_FOCUS_GAINED : GHOSTTY_FOCUS_LOST
            if ghostty_focus_encode(event, &buffer, buffer.count, &written) == GHOSTTY_SUCCESS {
                write(Array(buffer.prefix(written)))
            }
        }
        restartBlink()
    }

    func restartBlink() {
        blinkTimer?.invalidate()
        blinkVisible = true
        setNeedsDisplay(rowRect(frameState.cursor.row))
        guard focused, config.cursorBlink else { return }
        let timer = Timer(timeInterval: Self.blinkInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.blinkVisible.toggle()
            if self.frameState.cursor.blinking { self.setNeedsDisplay(self.rowRect(self.frameState.cursor.row)) }
        }
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            setFocused(true)
            delegate?.terminalSurfaceDidFocus(self)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { setFocused(false) }
        return accepted
    }

    private static func loginShell() -> String? {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return nil }
        return String(cString: shell)
    }
}

struct VTCellPosition: Equatable {
    let column: Int
    let row: Int
}
