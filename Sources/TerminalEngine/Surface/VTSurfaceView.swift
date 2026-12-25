import AppKit
import InterfaceKit
import TerminalCore
import os

struct VTSurfaceOptions {
    let config: AppConfig
    let palette: ThemePalette
    let resourcesDirectory: URL?
    let workingDirectory: String?
}

struct VTCellPosition: Equatable {
    let column: Int
    let row: Int
}

final class VTSurfaceView: NSView, TerminalSurface {
    static let padding = CGSize(width: 18, height: 12)
    static let scrollbarLinger: TimeInterval = 1.2
    static let scrollbarWidth: CGFloat = 4
    static let scrollbarHoverWidth: CGFloat = 9
    static let renderHoldTimeout: TimeInterval = 1
    static let colorCacheLimit = 4_096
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
    var liveResizeScheduled = false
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
    let copyBlink = CopyBlink()
    var lastBlockVersion = -1
    var lastBlockResolve = Date.distantPast
    var colorCache: [UInt32: CGColor] = [:]
    var blinkTimer: Timer?
    var holdRecheckScheduled = false
    var holdSkippedSince: Date?
    var isFirstResponder = false
    var keyObservers: [NSObjectProtocol] = []
    let frames = VTFrameScheduler()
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
        copyBlink.onChange = { [weak self] in self?.needsDisplay = true }
        frames.onFrame = { [weak self] in self?.refresh() }
        frames.onBackgroundFrame = { [weak self] in self?.updateBlocks(force: false) }
        session.onOutput = { [weak self] in self?.scheduleRefresh() }
        session.confirmUnsafePaste = { [weak self] text in self?.confirmUnsafePaste(text) ?? false }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        blinkTimer?.invalidate()
        frames.stop()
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
        layer?.backgroundColor = CGColor.make(palette.background)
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
        frames.stop()
        session.terminate()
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

    func scheduleRefresh() { frames.request() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        frames.attach(to: self)
        observeKeyState()
        guard !session.isClosed else { return }
        guard window != nil else {
            if session.isRunning { frames.wake() }
            return
        }
        viewDidChangeBackingProperties()
        if !session.isRunning { session.start(grid: sessionGrid) }
        needsDisplay = true
        frames.requestNow()
    }

}
