import AppKit
import TerminalCore
import os

struct VTSurfaceOptions {
    let config: AppConfig
    let palette: ThemePalette
    let resourcesDirectory: URL?
    let workingDirectory: String?
}

final class VTSurfaceView: NSView, TerminalSurface {
    static let padding = CGSize(width: 18, height: 12)
    static let blinkInterval: TimeInterval = 0.6
    static let scrollbarLinger: TimeInterval = 1.2
    static let scrollbarWidth: CGFloat = 4
    static let scrollbarHoverWidth: CGFloat = 9
    static let renderHoldTimeout: TimeInterval = 1
    static let idleFramesBeforePause = 4
    static let colorCacheLimit = 4_096
    static let backgroundRefreshInterval: TimeInterval = 0.25
    static let blockResolveInterval: TimeInterval = 0.5
    static let signposter = OSSignposter(subsystem: "dev.personal.terminal-h", category: .pointsOfInterest)

    weak var delegate: TerminalSurfaceDelegate?

    let session: TerminalSession
    let reader: VTFrameReader
    let keyEncoder: VTKeyEncoder
    let mouseEncoder: VTMouseEncoder
    let selectionGesture: VTSelectionGesture
    var frameState = VTFrame()
    var font: VTFont {
        didSet { glyphCache.removeAll() }
    }
    let glyphCache = VTGlyphCache()
    var config: AppConfig
    var palette: ThemePalette

    var focused = false
    var shellActivity = ShellActivity()
    var keyInterceptor: ((NSEvent) -> Bool)?
    var onInputEditorRequest: (() -> Void)?
    var onInputEditorInsert: ((String) -> Void)?
    var inputEditorActive = false {
        didSet { if inputEditorActive != oldValue { needsDisplay = true } }
    }
    var blinkVisible = true
    var markedText = NSMutableAttributedString()
    var keyTextAccumulator: [String]?
    var scrollRemainder: CGFloat = 0
    var pressedCell: VTCellPosition?
    private var liveResizeScheduled = false
    private static let liveResizeInterval: TimeInterval = 0.05
    var linkPressSwallowed = false
    var isSelecting = false
    var pointerOverLink = false
    var scrollbar = VTScrollbar(total: 0, offset: 0, length: 0)
    var scrollbarVisibleUntil = Date.distantPast
    var scrollbarHovered = false
    var scrollbarGrab: CGFloat?
    var blockSpans: [VTBlockSpan] = []
    var selectedBlockID: Int?
    var hoveredBlockID: Int?
    var flashedBlockID: Int?
    var lastBlockVersion = -1
    var lastBlockResolve = Date.distantPast
    var colorCache: [UInt32: CGColor] = [:]
    private var blinkTimer: Timer?
    private var displayLink: CADisplayLink?
    private var idleFrames = 0
    private var holdRecheckScheduled = false
    private var holdSkippedSince: Date?
    private var isFirstResponder = false
    private var keyObservers: [NSObjectProtocol] = []
    private var backgroundRefreshScheduled = false
    private let refreshLock = NSLock()
    private var refreshPending = false
    private let clipboard = PasteboardClipboard()
    var findSearch: VTSearch?
    var findState = FindState()
    var findViewport = VTSearchViewport()
    var findTimer: Timer?
    var onFindStateChange: ((FindState) -> Void)?

    var terminal: VTTerminal { session.terminal }

    init(options: VTSurfaceOptions) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard
            let session = TerminalSession(
                config: options.config, palette: options.palette, resourcesDirectory: options.resourcesDirectory,
                workingDirectory: options.workingDirectory),
            let reader = VTFrameReader(),
            let keyEncoder = VTKeyEncoder(),
            let mouseEncoder = VTMouseEncoder(),
            let selectionGesture = VTSelectionGesture()
        else { fatalError("libghostty-vt could not allocate a terminal") }
        self.session = session
        self.reader = reader
        self.keyEncoder = keyEncoder
        self.mouseEncoder = mouseEncoder
        self.selectionGesture = selectionGesture
        config = options.config
        palette = options.palette
        font = VTFont(family: options.config.fontFamily, size: CGFloat(options.config.fontSize), scale: scale)
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL, .string])
        session.delegate = self
        session.clipboard = clipboard
        session.onOutput = { [weak self] in self?.scheduleRefresh() }
        session.confirmUnsafePaste = { [weak self] text in self?.confirmUnsafePaste(text) ?? false }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        blinkTimer?.invalidate()
        displayLink?.invalidate()
        selectionGesture.free(terminal: terminal)
        session.terminate()
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    var view: NSView { self }

    var workingDirectory: String? { session.workingDirectory }

    var runningProcessName: String? { session.foregroundProcess?.name }

    var shellProcessID: Int32? { session.shellProcessID }

    var activity: ShellActivity { shellActivity }

    var shellPrompt: String? { session.shellPrompt }

    var isFocused: Bool { window?.firstResponder === self }

    func apply(palette: ThemePalette) {
        self.palette = palette
        terminal.apply(palette: palette)
        colorCache.removeAll()
        layer?.backgroundColor =
            NSColor(
                srgbRed: palette.background.red, green: palette.background.green, blue: palette.background.blue,
                alpha: 1
            ).cgColor
        lastBlockVersion = -1
        scheduleRefresh()
        needsDisplay = true
    }

    func focus() { window?.makeFirstResponder(self) }

    func insert(_ text: String) { session.paste(text) }

    func submit() { session.submit() }

    func execute(_ command: String) { session.execute(command) }

    func sendControl(_ byte: UInt8) { session.write([byte]) }

    func perform(_ action: TerminalAction) {
        switch action {
        case .increaseFontSize: adjustFontSize(by: 1)
        case .decreaseFontSize: adjustFontSize(by: -1)
        case .resetFontSize: resetFontSize()
        case .clearScreen: session.clearScreen()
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
        blinkTimer?.invalidate()
        displayLink?.invalidate()
        displayLink = nil
        session.terminate()
    }

    func adjustFontSize(by delta: CGFloat) {
        let size = min(max(font.size + delta, VTFont.minimumSize), VTFont.maximumSize)
        applyFont(size: size)
    }

    func resetFontSize() {
        applyFont(size: CGFloat(config.fontSize))
    }

    func apply(_ newConfig: AppConfig) {
        let fontChanged = newConfig.fontFamily != config.fontFamily || newConfig.fontSize != config.fontSize
        config = newConfig
        session.apply(newConfig)
        if fontChanged { applyFont(size: CGFloat(newConfig.fontSize)) }
        restartBlink()
    }

    func write(_ bytes: [UInt8]) { session.write(bytes) }

    func writePaste(_ text: String) { session.paste(text) }

    func scheduleRefresh() {
        refreshLock.lock()
        let wake = !refreshPending
        refreshPending = true
        refreshLock.unlock()
        guard wake else { return }
        if Thread.isMainThread {
            wakeDisplay()
        } else {
            DispatchQueue.main.async { [weak self] in self?.wakeDisplay() }
        }
    }

    private func wakeDisplay() {
        guard let displayLink else {
            if window == nil {
                scheduleBackgroundRefresh()
            } else {
                displayTick()
            }
            return
        }
        idleFrames = 0
        displayLink.isPaused = false
    }

    private func scheduleBackgroundRefresh() {
        guard !backgroundRefreshScheduled else { return }
        backgroundRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.backgroundRefreshInterval) { [weak self] in
            guard let self else { return }
            self.backgroundRefreshScheduled = false
            guard self.window == nil else { return }
            self.refreshLock.lock()
            self.refreshPending = false
            self.refreshLock.unlock()
            self.updateBlocks(force: false)
        }
    }

    private func markRefreshPending() {
        refreshLock.lock()
        refreshPending = true
        refreshLock.unlock()
    }

    fileprivate func displayTick() {
        refreshLock.lock()
        let pending = refreshPending
        refreshPending = false
        refreshLock.unlock()
        guard pending else {
            idleFrames += 1
            if idleFrames >= Self.idleFramesBeforePause { displayLink?.isPaused = true }
            return
        }
        idleFrames = 0
        refresh()
    }

    private func refresh() {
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

    private var sessionGrid: SessionGrid {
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        observeKeyState()
        guard !session.isClosed else { return }
        guard window != nil else {
            if session.isRunning { wakeDisplay() }
            return
        }
        viewDidChangeBackingProperties()
        if !session.isRunning { session.start(grid: sessionGrid) }
        let link = displayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
        markRefreshPending()
        needsDisplay = true
        wakeDisplay()
    }

    private func applyFont(size: CGFloat) {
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

    private func observeKeyState() {
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        updateFocus()
        guard let window else { return }
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFocus() }
            }
        }
    }

    private func updateFocus() {
        let value = isFirstResponder && window?.isKeyWindow == true
        guard focused != value else { return }
        focused = value
        session.reportFocus(value)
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
            isFirstResponder = true
            updateFocus()
            delegate?.terminalSurfaceDidFocus(self)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            inputContext?.discardMarkedText()
            unmarkText()
            isFirstResponder = false
            updateFocus()
        }
        return accepted
    }
}

extension VTSurfaceView: TerminalSessionDelegate {
    func sessionDidChangeTitle(_ title: String) {
        delegate?.terminalSurface(self, didChangeTitle: title)
    }

    func sessionDidChangeWorkingDirectory(_ path: String) {
        delegate?.terminalSurface(self, didChangeWorkingDirectory: path)
    }

    func sessionDidRingBell() {
        guard let window, !(NSApp.isActive && window.isKeyWindow) else { return }
        NSApp.requestUserAttention(.informationalRequest)
    }

    func sessionDidExit() {
        blinkTimer?.invalidate()
        displayLink?.invalidate()
        displayLink = nil
        delegate?.terminalSurfaceDidClose(self)
    }
}

private final class DisplayLinkTarget: NSObject {
    private weak var view: VTSurfaceView?

    init(_ view: VTSurfaceView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let view else {
            link.invalidate()
            return
        }
        view.displayTick()
    }
}

private final class PasteboardClipboard: SessionClipboard {
    func write(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct VTCellPosition: Equatable {
    let column: Int
    let row: Int
}
