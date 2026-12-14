import AppKit

extension VTSurfaceView {
    private static let escapeKeyCode: UInt16 = 0x35

    private static let firstPrintableScalar: UInt32 = 0x20
    private static let functionKeyRange: ClosedRange<UInt32> = 0xF700...0xF8FF

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> VTModifiers {
        var modifiers: VTModifiers = []
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.capsLock) { modifiers.insert(.capsLock) }
        return modifiers
    }

    override func keyDown(with event: NSEvent) {
        if markedText.length == 0, let keyInterceptor, keyInterceptor(event) { return }
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        NSCursor.setHiddenUntilMouseMoves(true)
        if selectedBlockID != nil, event.keyCode == Self.escapeKeyCode, markedText.length == 0 {
            deselectBlock()
            return
        }
        deselectBlock()
        let translation = translationEvent(for: event)
        let action: VTKeyAction = event.isARepeat ? .repeating : .press
        keyTextAccumulator = []
        defer { keyTextAccumulator = nil }
        let hadMarkedText = markedText.length > 0

        interpretKeyEvents([translation])
        let composing = markedText.length > 0
        if composing || hadMarkedText { setNeedsDisplay(rowRect(frameState.cursor.row)) }

        if let committed = keyTextAccumulator, !committed.isEmpty {
            for text in committed {
                if hadMarkedText {
                    writeText(text)
                } else {
                    sendKey(action, event: event, translation: translation, text: text)
                }
            }
            return
        }
        guard !composing, !hadMarkedText else { return }
        sendKey(action, event: event, translation: translation, text: Self.keyText(translation))
    }

    override func keyUp(with event: NSEvent) {
        guard !event.modifierFlags.contains(.command) else { return }
        sendKey(.release, event: event, translation: event, text: nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, focused else { return false }
        let flags = event.modifierFlags
        let key = event.charactersIgnoringModifiers
        guard flags.contains(.control), !flags.contains(.command), key == "\r" || key == "/" else { return false }
        keyDown(with: event)
        return true
    }

    override func doCommand(by selector: Selector) {}

    private func translationEvent(for event: NSEvent) -> NSEvent {
        guard config.optionAsMeta, event.modifierFlags.contains(.option) else { return event }
        let flags = event.modifierFlags.subtracting(.option)
        return NSEvent.keyEvent(
            with: event.type, location: event.locationInWindow, modifierFlags: flags, timestamp: event.timestamp,
            windowNumber: event.windowNumber, context: nil,
            characters: event.characters(byApplyingModifiers: flags) ?? "",
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "", isARepeat: event.isARepeat,
            keyCode: event.keyCode) ?? event
    }

    private func sendKey(_ action: VTKeyAction, event: NSEvent, translation: NSEvent, text: String?) {
        let printable = text.flatMap { text -> String? in
            guard let first = text.unicodeScalars.first, first.value >= Self.firstPrintableScalar else { return nil }
            return text
        }
        let consumed = Self.modifiers(translation.modifierFlags.subtracting([.control, .command]))
        let unshifted = event.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0
        let input = VTKeyInput(
            action: action, keyCode: event.keyCode, modifiers: Self.modifiers(event.modifierFlags),
            consumedModifiers: printable == nil ? [] : consumed, text: printable, unshiftedCodepoint: unshifted,
            composing: false)
        let bytes = keyEncoder.encode(input, terminal: terminal, optionAsAlt: config.optionAsMeta)
        guard !bytes.isEmpty else { return }
        if action != .release {
            terminal.clearSelection()
            terminal.scrollToBottom()
            restartBlink()
        }
        write(bytes)
        scheduleRefresh()
    }

    private func writeText(_ text: String) {
        guard !text.isEmpty else { return }
        terminal.scrollToBottom()
        write(Array(text.utf8))
        scheduleRefresh()
    }

    private static func keyText(_ event: NSEvent) -> String? {
        guard let characters = event.characters else { return nil }
        guard characters.count == 1, let scalar = characters.unicodeScalars.first else { return characters }
        if scalar.value < firstPrintableScalar {
            return event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.control))
        }
        return functionKeyRange.contains(scalar.value) ? nil : characters
    }

    func cursorScreenRect() -> NSRect {
        let cursor = frameState.cursor
        let rect = cellRect(column: cursor.column + font.columns(for: markedText.string), row: cursor.row)
        let windowRect = convert(rect, to: nil)
        return window?.convertToScreen(windowRect) ?? windowRect
    }
}

extension VTSurfaceView: NSTextInputClient {
    func hasMarkedText() -> Bool { markedText.length > 0 }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: 0, length: markedText.length) : NSRange(location: NSNotFound, length: 0)
    }

    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        switch string {
        case let attributed as NSAttributedString: markedText = NSMutableAttributedString(attributedString: attributed)
        case let plain as String: markedText = NSMutableAttributedString(string: plain)
        default: return
        }
        setNeedsDisplay(rowRect(frameState.cursor.row))
    }

    func unmarkText() {
        guard hasMarkedText() else { return }
        markedText.mutableString.setString("")
        setNeedsDisplay(rowRect(frameState.cursor.row))
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
        -> NSAttributedString?
    { nil }

    func characterIndex(for point: NSPoint) -> Int { 0 }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        cursorScreenRect()
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text: String
        switch string {
        case let attributed as NSAttributedString: text = attributed.string
        case let plain as String: text = plain
        default: return
        }
        unmarkText()
        if keyTextAccumulator != nil {
            keyTextAccumulator?.append(text)
            return
        }
        writeText(text)
    }
}
