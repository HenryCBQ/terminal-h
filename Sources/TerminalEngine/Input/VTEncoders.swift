import Foundation
internal import GhosttyVt

struct VTModifiers: OptionSet {
    let rawValue: UInt16

    static let shift = VTModifiers(rawValue: 1 << 0)
    static let control = VTModifiers(rawValue: 1 << 1)
    static let option = VTModifiers(rawValue: 1 << 2)
    static let command = VTModifiers(rawValue: 1 << 3)
    static let capsLock = VTModifiers(rawValue: 1 << 4)
}

enum VTKeyAction {
    case press
    case repeating
    case release

    var ghostty: GhosttyKeyAction {
        switch self {
        case .press: return GHOSTTY_KEY_ACTION_PRESS
        case .repeating: return GHOSTTY_KEY_ACTION_REPEAT
        case .release: return GHOSTTY_KEY_ACTION_RELEASE
        }
    }
}

struct VTKeyInput {
    var action: VTKeyAction
    var keyCode: UInt16
    var modifiers: VTModifiers
    var consumedModifiers: VTModifiers
    var text: String?
    var unshiftedCodepoint: UInt32
    var composing: Bool
}

final class VTKeyEncoder {
    private var encoder: GhosttyKeyEncoder?
    private var event: GhosttyKeyEvent?
    private var buffer = [UInt8](repeating: 0, count: 128)

    init?() {
        guard ghostty_key_encoder_new(nil, &encoder) == GHOSTTY_SUCCESS,
            ghostty_key_event_new(nil, &event) == GHOSTTY_SUCCESS
        else { return nil }
    }

    deinit {
        ghostty_key_event_free(event)
        ghostty_key_encoder_free(encoder)
    }

    func encode(_ input: VTKeyInput, terminal: VTTerminal, optionAsAlt: Bool) -> [UInt8] {
        guard let encoder, let event else { return [] }
        terminal.withLock { _ = ghostty_key_encoder_set_from_terminal(encoder, $0) }
        var optionMode = optionAsAlt ? GHOSTTY_OPTION_AS_ALT_TRUE : GHOSTTY_OPTION_AS_ALT_FALSE
        _ = ghostty_key_encoder_set(encoder, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &optionMode)

        _ = ghostty_key_event_set_action(event, input.action.ghostty)
        _ = ghostty_key_event_set_key(event, VTKeymap.macKeyCodes[input.keyCode] ?? GHOSTTY_KEY_UNIDENTIFIED)
        _ = ghostty_key_event_set_mods(event, input.modifiers.rawValue)
        _ = ghostty_key_event_set_consumed_mods(event, input.consumedModifiers.rawValue)
        _ = ghostty_key_event_set_composing(event, input.composing)
        _ = ghostty_key_event_set_unshifted_codepoint(event, input.unshiftedCodepoint)

        let utf8 = Array((input.text ?? "").utf8)
        return utf8.withUnsafeBufferPointer { text -> [UInt8] in
            _ = ghostty_key_event_set_utf8(event, GhosttyString(ptr: text.baseAddress, len: text.count))
            var written = 0
            let result = buffer.withUnsafeMutableBufferPointer {
                ghostty_key_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
            }
            _ = ghostty_key_event_set_utf8(event, GhosttyString(ptr: nil, len: 0))
            guard result == GHOSTTY_SUCCESS else { return [] }
            return Array(buffer.prefix(written))
        }
    }
}

enum VTMouseButton {
    case left
    case right
    case middle
    case wheelUp
    case wheelDown
    case wheelLeft
    case wheelRight

    var ghostty: GhosttyMouseButton {
        switch self {
        case .left: return GHOSTTY_MOUSE_BUTTON_LEFT
        case .right: return GHOSTTY_MOUSE_BUTTON_RIGHT
        case .middle: return GHOSTTY_MOUSE_BUTTON_MIDDLE
        case .wheelUp: return GHOSTTY_MOUSE_BUTTON_FOUR
        case .wheelDown: return GHOSTTY_MOUSE_BUTTON_FIVE
        case .wheelLeft: return GHOSTTY_MOUSE_BUTTON_SIX
        case .wheelRight: return GHOSTTY_MOUSE_BUTTON_SEVEN
        }
    }
}

enum VTMouseAction {
    case press
    case release
    case motion
}

struct VTMouseGeometry {
    var screenWidth: UInt32
    var screenHeight: UInt32
    var cellWidth: UInt32
    var cellHeight: UInt32
    var paddingLeft: UInt32
    var paddingTop: UInt32
}

final class VTMouseEncoder {
    private var encoder: GhosttyMouseEncoder?
    private var event: GhosttyMouseEvent?
    private var buffer = [UInt8](repeating: 0, count: 64)

    init?() {
        guard ghostty_mouse_encoder_new(nil, &encoder) == GHOSTTY_SUCCESS,
            ghostty_mouse_event_new(nil, &event) == GHOSTTY_SUCCESS
        else { return nil }
    }

    deinit {
        ghostty_mouse_event_free(event)
        ghostty_mouse_encoder_free(encoder)
    }

    func encode(
        action: VTMouseAction, button: VTMouseButton?, modifiers: VTModifiers, x: Double, y: Double,
        geometry: VTMouseGeometry, anyButtonPressed: Bool, terminal: VTTerminal
    ) -> [UInt8] {
        guard let encoder, let event else { return [] }
        terminal.withLock { _ = ghostty_mouse_encoder_set_from_terminal(encoder, $0) }
        var size = GhosttyMouseEncoderSize()
        size.size = MemoryLayout<GhosttyMouseEncoderSize>.size
        size.screen_width = geometry.screenWidth
        size.screen_height = geometry.screenHeight
        size.cell_width = geometry.cellWidth
        size.cell_height = geometry.cellHeight
        size.padding_left = geometry.paddingLeft
        size.padding_right = geometry.paddingLeft
        size.padding_top = geometry.paddingTop
        size.padding_bottom = geometry.paddingTop
        _ = ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size)
        var pressed = anyButtonPressed
        _ = ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed)

        switch action {
        case .press: _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_PRESS)
        case .release: _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_RELEASE)
        case .motion: _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_MOTION)
        }
        if let button {
            _ = ghostty_mouse_event_set_button(event, button.ghostty)
        } else {
            _ = ghostty_mouse_event_clear_button(event)
        }
        _ = ghostty_mouse_event_set_mods(event, modifiers.rawValue)
        _ = ghostty_mouse_event_set_position(event, GhosttyMousePosition(x: Float(x), y: Float(y)))

        var written = 0
        let result = buffer.withUnsafeMutableBufferPointer {
            ghostty_mouse_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
        }
        guard result == GHOSTTY_SUCCESS else { return [] }
        return Array(buffer.prefix(written))
    }
}

enum VTSelectionPhase {
    case press
    case drag
    case release
}

final class VTSelectionGesture {
    private var gesture: GhosttySelectionGesture?
    private var events: [VTSelectionPhase: GhosttySelectionGestureEvent] = [:]

    init?() {
        guard ghostty_selection_gesture_new(nil, &gesture) == GHOSTTY_SUCCESS else { return nil }
        let types: [(VTSelectionPhase, GhosttySelectionGestureEventType)] = [
            (.press, GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_PRESS),
            (.drag, GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_DRAG),
            (.release, GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_RELEASE),
        ]
        for (phase, type) in types {
            var event: GhosttySelectionGestureEvent?
            guard ghostty_selection_gesture_event_new(nil, &event, type) == GHOSTTY_SUCCESS, let event else {
                return nil
            }
            events[phase] = event
        }
    }

    func free(terminal: VTTerminal) {
        events.values.forEach { ghostty_selection_gesture_event_free($0) }
        events.removeAll()
        guard let gesture else { return }
        terminal.withLock { ghostty_selection_gesture_free(gesture, $0) }
        self.gesture = nil
    }

    func handle(
        _ phase: VTSelectionPhase, column: Int, row: Int, x: Double, y: Double, timestamp: TimeInterval,
        repeatInterval: TimeInterval, geometry: VTMouseGeometry, columns: Int, terminal: VTTerminal
    ) {
        guard let gesture, let event = events[phase] else { return }
        terminal.withLock { handle in
            var ref = GhosttyGridRef()
            var point = GhosttyPoint()
            point.tag = GHOSTTY_POINT_TAG_VIEWPORT
            point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: column), y: UInt32(clamping: row))
            guard ghostty_terminal_grid_ref(handle, point, &ref) == GHOSTTY_SUCCESS else { return }
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REF, &ref)

            var position = GhosttySurfacePosition(x: x, y: y)
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position)

            var bounds = GhosttySelectionGestureGeometry(
                columns: UInt32(columns), cell_width: geometry.cellWidth, padding_left: geometry.paddingLeft,
                screen_height: geometry.screenHeight)
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &bounds)

            if phase == .press {
                var time = UInt64(max(timestamp, 0) * 1_000_000_000)
                var interval = UInt64(repeatInterval * 1_000_000_000)
                _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_TIME_NS, &time)
                _ = ghostty_selection_gesture_event_set(
                    event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_INTERVAL_NS, &interval)
            }

            var selection = GhosttySelection()
            let result = ghostty_selection_gesture_event(gesture, handle, event, &selection)
            if result == GHOSTTY_SUCCESS {
                _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
            } else if phase == .press {
                _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
            }
        }
    }
}

extension VTTerminal {
    func selectAll() {
        withLock { handle in
            var selection = GhosttySelection()
            if ghostty_terminal_select_all(handle, &selection) == GHOSTTY_SUCCESS {
                _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
            }
        }
    }

    func clearSelection() {
        withLock { _ = ghostty_terminal_set($0, GHOSTTY_TERMINAL_OPT_SELECTION, nil) }
    }

    func selectedText() -> String? {
        withLock { handle -> String? in
            var selection = GhosttySelection()
            guard ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS else {
                return nil
            }
            var formatter: GhosttyFormatter?
            guard ghostty_formatter_terminal_new(nil, &formatter, handle) == GHOSTTY_SUCCESS, let formatter else {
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
            guard ghostty_formatter_format_alloc(formatter, nil, &pointer, &length) == GHOSTTY_SUCCESS, let pointer
            else { return nil }
            defer { ghostty_free(nil, pointer, length) }
            return String(decoding: UnsafeBufferPointer(start: pointer, count: length), as: UTF8.self)
        }
    }
}
