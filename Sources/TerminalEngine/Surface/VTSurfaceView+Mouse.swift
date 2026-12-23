import AppKit
import TerminalCore

extension VTSurfaceView {
    private static let wheelLinesPerNotch: CGFloat = 3
    private static let alternateScrollMode: UInt16 = 1007
    private static let leftArrowKeyCode: UInt16 = 0x7B
    private static let rightArrowKeyCode: UInt16 = 0x7C

    private var mouseGeometry: VTMouseGeometry {
        let scale = window?.backingScaleFactor ?? 2
        return VTMouseGeometry(
            screenWidth: UInt32(max(bounds.width * scale, 0)), screenHeight: UInt32(max(bounds.height * scale, 0)),
            cellWidth: UInt32(max((font.cellWidth * scale).rounded(), 1)),
            cellHeight: UInt32(max((font.cellHeight * scale).rounded(), 1)),
            paddingLeft: UInt32(Self.padding.width * scale), paddingTop: UInt32(Self.padding.height * scale))
    }

    private func location(of event: NSEvent) -> (point: NSPoint, pixels: NSPoint, column: Int, row: Int) {
        let point = convert(event.locationInWindow, from: nil)
        let scale = window?.backingScaleFactor ?? 2
        let column = Int(((point.x - origin.x) / font.cellWidth).rounded(.down))
        let row = Int(((point.y - origin.y) / font.cellHeight).rounded(.down))
        let maxColumn = max(frameState.columns - 1, 0)
        let maxRow = max(frameState.rows.count - 1, 0)
        return (
            point, NSPoint(x: point.x * scale, y: point.y * scale), min(max(column, 0), maxColumn),
            min(max(row, 0), maxRow)
        )
    }

    private func reportsMouse(_ event: NSEvent) -> Bool {
        !event.modifierFlags.contains(.shift) && terminal.tracksMouse
    }

    private func sendMouse(_ action: VTMouseAction, button: VTMouseButton?, event: NSEvent, pressed: Bool) {
        let position = location(of: event).pixels
        let bytes = mouseEncoder.encode(
            action: action, button: button, modifiers: Self.modifiers(event.modifierFlags), x: position.x,
            y: position.y, geometry: mouseGeometry, anyButtonPressed: pressed, terminal: terminal)
        write(bytes)
    }

    private func select(_ phase: VTSelectionPhase, event: NSEvent) {
        let position = location(of: event)
        selectionGesture.handle(
            phase, column: position.column, row: position.row, x: position.pixels.x, y: position.pixels.y,
            timestamp: event.timestamp, repeatInterval: NSEvent.doubleClickInterval, geometry: mouseGeometry,
            columns: frameState.columns, terminal: terminal)
        scheduleRefresh()
    }

    var scrollbarGeometry: VTScrollbarGeometry { VTScrollbarGeometry(height: bounds.height, scrollbar: scrollbar) }

    private func isOverScrollbar(_ point: NSPoint) -> Bool {
        scrollbarGeometry.isScrollable && point.x >= bounds.maxX - VTScrollbarGeometry.hitWidth
    }

    private func beginScrollbarDrag(at point: NSPoint) {
        let geometry = scrollbarGeometry
        if geometry.thumbContains(y: point.y) {
            scrollbarGrab = point.y - geometry.thumbTop
        } else {
            terminal.scrollViewport(toRow: geometry.offset(centeringThumbAt: point.y))
            scrollbarGrab = geometry.thumbHeight / 2
        }
        setNeedsDisplay(scrollbarTrack)
        scheduleRefresh()
    }

    private func dragScrollbar(to point: NSPoint) {
        guard let grab = scrollbarGrab else { return }
        terminal.scrollViewport(toRow: scrollbarGeometry.offset(forThumbTop: point.y - grab))
        scheduleRefresh()
    }

    private func setScrollbarHovered(_ hovered: Bool) {
        guard hovered != scrollbarHovered else { return }
        scrollbarHovered = hovered
        (hovered ? NSCursor.arrow : NSCursor.iBeam).set()
        if !hovered {
            pointerOverLink = false
            revealScrollbar()
        }
        setNeedsDisplay(scrollbarTrack)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        if isOverScrollbar(point) {
            beginScrollbarDrag(at: point)
            return
        }
        let position = location(of: event)
        if event.modifierFlags.intersection([.command, .option, .shift, .control]) == .control, !reportsMouse(event) {
            showContextMenu(for: event)
            return
        }
        pressedCell = VTCellPosition(column: position.column, row: position.row)
        if position.point.x < Self.padding.width, !terminal.tracksMouse {
            pressedCell = nil
            selectBlock(atViewportRow: position.row)
            return
        }
        if !event.modifierFlags.contains(.command) { deselectBlock() }
        if event.modifierFlags.contains(.command), link(at: position.column, row: position.row) != nil {
            linkPressSwallowed = true
            return
        }
        if reportsMouse(event) {
            sendMouse(.press, button: .left, event: event, pressed: true)
        } else {
            isSelecting = true
            select(.press, event: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if scrollbarGrab != nil {
            dragScrollbar(to: convert(event.locationInWindow, from: nil))
            return
        }
        let position = location(of: event)
        if pressedCell != VTCellPosition(column: position.column, row: position.row) { pressedCell = nil }
        if linkPressSwallowed { return }
        if reportsMouse(event) {
            sendMouse(.motion, button: .left, event: event, pressed: true)
        } else if isSelecting {
            select(.drag, event: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if scrollbarGrab != nil {
            scrollbarGrab = nil
            setScrollbarHovered(isOverScrollbar(convert(event.locationInWindow, from: nil)))
            setNeedsDisplay(scrollbarTrack)
            return
        }
        let position = location(of: event)
        let clicked = pressedCell == VTCellPosition(column: position.column, row: position.row)
        pressedCell = nil
        let pressWasSwallowed = linkPressSwallowed
        linkPressSwallowed = false
        if clicked, event.modifierFlags.contains(.command), let url = link(at: position.column, row: position.row) {
            follow(url)
            return
        }
        if pressWasSwallowed { return }
        if reportsMouse(event) {
            sendMouse(.release, button: .left, event: event, pressed: false)
            return
        }
        guard isSelecting else { return }
        isSelecting = false
        select(.release, event: event)
        guard clicked, event.clickCount == 1,
            event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
        else { return }
        if inputEditorActive {
            onInputEditorRequest?()
        } else {
            moveCursor(toColumn: position.column, row: position.row)
        }
    }

    private func showContextMenu(for event: NSEvent) {
        let position = location(of: event)
        let menu = blockMenu(atViewportRow: position.row, link: link(at: position.column, row: position.row))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    func follow(_ url: URL) {
        switch VTLinkPolicy.action(for: url) {
        case .open: NSWorkspace.shared.open(url)
        case .file:
            let target = VTFileLink(url: url)
            delegate?.terminalSurface(self, openFile: target.file, line: target.line)
        case .reject: NSSound.beep()
        }
    }

    func link(at column: Int, row: Int) -> URL? {
        guard row < frameState.rows.count else { return nil }
        if let uri = terminal.hyperlink(column: column, row: row), let url = URL(string: uri) { return url }
        guard let line = VTRowText.logicalLine(in: frameState, row: row, column: column) else { return nil }
        let text = line.text
        if let url = VTLinkDetector.url(in: text.text, columns: text.cellOfUnit, column: line.cell) { return url }
        guard let candidate = VTPathDetector.candidate(in: text.text, columns: text.cellOfUnit, column: line.cell)
        else { return nil }
        return VTPathDetector.resolve(candidate, workingDirectory: workingDirectory)
    }

    private func moveCursor(toColumn column: Int, row: Int) {
        let cursor = frameState.cursor
        guard config.shellIntegration, cursor.visible, !terminal.isAlternateScreen, terminal.isCursorAtPrompt,
            let inputRows = VTCursorMotion.inputRows(
                in: frameState.rows, promptRow: blockSpans.last.map { viewportRow($0.firstRow) },
                cursorRow: cursor.row),
            inputRows.contains(row)
        else { return }
        let distance = VTCursorMotion.arrowPresses(
            in: frameState.rows, columns: frameState.columns, wraps: frameState.wrapsIntoNextRow,
            from: VTCellPosition(column: cursor.column, row: cursor.row), to: VTCellPosition(column: column, row: row))
        guard distance != 0 else { return }
        let arrow = VTKeyInput(
            action: .press, keyCode: distance < 0 ? Self.leftArrowKeyCode : Self.rightArrowKeyCode, modifiers: [],
            consumedModifiers: [], text: nil, unshiftedCodepoint: 0, composing: false)
        let bytes = keyEncoder.encode(arrow, terminal: terminal, optionAsAlt: config.optionAsMeta)
        guard !bytes.isEmpty else { return }
        write(Array(Array(repeating: bytes, count: abs(distance)).joined()))
        restartBlink()
    }

    private func updatePointer(for event: NSEvent) {
        let position = location(of: event)
        let target = event.modifierFlags.contains(.command) ? link(at: position.column, row: position.row) : nil
        let destination = target.map { $0.isFileURL ? $0.path : $0.absoluteString }
        if toolTip != destination { toolTip = destination }
        let overLink = target != nil
        guard overLink != pointerOverLink else { return }
        pointerOverLink = overLink
        (overLink ? NSCursor.pointingHand : NSCursor.iBeam).set()
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window, window.isKeyWindow else { return }
        let point = window.mouseLocationOutsideOfEventStream
        guard bounds.contains(convert(point, from: nil)),
            let synthetic = NSEvent.mouseEvent(
                with: .mouseMoved, location: point, modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
        else { return }
        updatePointer(for: synthetic)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard reportsMouse(event) else {
            showContextMenu(for: event)
            return
        }
        sendMouse(.press, button: .right, event: event, pressed: true)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard reportsMouse(event) else { return }
        sendMouse(.release, button: .right, event: event, pressed: false)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard reportsMouse(event), event.buttonNumber == 2 else { return }
        sendMouse(.press, button: .middle, event: event, pressed: true)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard reportsMouse(event), event.buttonNumber == 2 else { return }
        sendMouse(.release, button: .middle, event: event, pressed: false)
    }

    override func mouseMoved(with event: NSEvent) {
        let overScrollbar = isOverScrollbar(convert(event.locationInWindow, from: nil))
        setScrollbarHovered(overScrollbar)
        if overScrollbar { return }
        updatePointer(for: event)
        setHoveredBlock(atViewportRow: terminal.tracksMouse ? nil : location(of: event).row)
        guard reportsMouse(event) else { return }
        sendMouse(.motion, button: nil, event: event, pressed: false)
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self, userInfo: nil))
        super.updateTrackingAreas()
    }

    override func mouseExited(with event: NSEvent) {
        setHoveredBlock(atViewportRow: nil)
        setScrollbarHovered(false)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        let lines: Int
        if event.hasPreciseScrollingDeltas {
            scrollRemainder += delta / font.cellHeight
            lines = Int(scrollRemainder.rounded(.towardZero))
            scrollRemainder -= CGFloat(lines)
        } else {
            lines = Int((delta * Self.wheelLinesPerNotch).rounded(.awayFromZero))
        }
        guard lines != 0 else { return }

        if reportsMouse(event) {
            let button: VTMouseButton = lines > 0 ? .wheelUp : .wheelDown
            for _ in 0..<min(abs(lines), 10) { sendMouse(.press, button: button, event: event, pressed: false) }
            return
        }
        if terminal.isAlternateScreen, terminal.mode(Self.alternateScrollMode) {
            let arrow: [UInt8] =
                terminal.mode(1)
                ? (lines > 0 ? [0x1B, 0x4F, 0x41] : [0x1B, 0x4F, 0x42])
                : (lines > 0 ? [0x1B, 0x5B, 0x41] : [0x1B, 0x5B, 0x42])
            for _ in 0..<min(abs(lines), 10) { write(arrow) }
            return
        }
        terminal.scrollViewport(by: -lines)
        revealScrollbar()
        scheduleRefresh()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            as? [URL], !urls.isEmpty
        {
            if !insertIntoInputEditor(Self.shellEscaped(urls)) { writePaste(Self.shellEscaped(urls)) }
            return true
        }
        guard let text = pasteboard.string(forType: .string) else { return false }
        if !insertIntoInputEditor(text) { pasteFromUser(text) }
        return true
    }

    private func insertIntoInputEditor(_ text: String) -> Bool {
        guard inputEditorActive, let onInputEditorInsert else { return false }
        onInputEditorInsert(text)
        return true
    }

    static func shellEscaped(_ urls: [URL]) -> String {
        urls.map { shellEscaped(path: $0.path) }.joined(separator: " ")
    }

    static func shellEscaped(path: String) -> String {
        guard path.unicodeScalars.contains(where: isControl) else { return ShellQuoting.escape(path) }
        let body = path.unicodeScalars.map { scalar -> String in
            switch scalar {
            case "\\": return "\\\\"
            case "'": return "\\'"
            case "\n": return "\\n"
            case "\t": return "\\t"
            case "\r": return "\\r"
            case _ where isControl(scalar): return String(format: "\\x%02X", scalar.value)
            default: return String(scalar)
            }
        }.joined()
        return "$'" + body + "'"
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || scalar.value == 0x7F
    }

    @objc func copy(_ sender: Any?) {
        guard let text = terminal.selectedText(), !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            as? [URL], !urls.isEmpty
        {
            if !insertIntoInputEditor(Self.shellEscaped(urls)) { writePaste(Self.shellEscaped(urls)) }
        } else if let text = pasteboard.string(forType: .string) {
            if !insertIntoInputEditor(text) { pasteFromUser(text) }
        }
    }

    @objc override func selectAll(_ sender: Any?) {
        terminal.selectAll()
        scheduleRefresh()
    }
}
