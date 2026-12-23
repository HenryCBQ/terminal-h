import Foundation
import TerminalCore
internal import GhosttyVt

struct VTBlock: Equatable {
    let id: Int
    let command: String
    let promptRow: Int
    let outputRow: Int?
    let started: Date?
    let finished: Date?
    let exitCode: Int32?

    var ran: Bool { started != nil }

    var outcome: CommandOutcome { CommandOutcome(finished: finished != nil, exitCode: exitCode) }

    var duration: TimeInterval? {
        guard let started, let finished else { return nil }
        return finished.timeIntervalSince(started)
    }
}

final class VTBlockRecorder {
    static let limit = 500

    private final class Entry {
        let id: Int
        var prompt: GhosttyTrackedGridRef
        var input: GhosttyTrackedGridRef?
        var output: GhosttyTrackedGridRef?
        var command = ""
        var started: Date?
        var finished: Date?
        var exitCode: Int32?

        init(id: Int, prompt: GhosttyTrackedGridRef) {
            self.id = id
            self.prompt = prompt
        }

        func free() {
            ghostty_tracked_grid_ref_free(prompt)
            ghostty_tracked_grid_ref_free(input)
            ghostty_tracked_grid_ref_free(output)
        }
    }

    private var entries: [Entry] = []
    private var nextID = 0
    private(set) var version = 0

    deinit { entries.forEach { $0.free() } }

    func reset() {
        entries.forEach { $0.free() }
        entries.removeAll()
        version += 1
    }

    func handle(_ event: GhosttyTerminalSemanticPrompt, terminal: GhosttyTerminal, now: Date) {
        guard !Self.isAlternateScreen(terminal) else { return }
        switch event.kind {
        case GHOSTTY_SEMANTIC_PROMPT_PROMPT_START where event.prompt_kind == GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY:
            startPrompt(terminal: terminal)
        case GHOSTTY_SEMANTIC_PROMPT_INPUT_START:
            guard let entry = entries.last, entry.output == nil else { return }
            entry.input = Self.retrack(entry.input, terminal: terminal)
        case GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START:
            guard let entry = entries.last, entry.output == nil else { return }
            let reported = VTTerminal.text(event.command).trimmingCharacters(in: .whitespacesAndNewlines)
            entry.command = reported.isEmpty ? Self.typedCommand(entry, terminal: terminal) : reported
            entry.output = Self.retrack(nil, terminal: terminal)
            entry.started = now
        case GHOSTTY_SEMANTIC_PROMPT_COMMAND_END:
            guard let entry = entries.last(where: { $0.started != nil }), entry.finished == nil else { return }
            entry.finished = now
            entry.exitCode = event.has_exit_code ? event.exit_code : nil
        default:
            return
        }
        version += 1
    }

    func resolve(terminal: GhosttyTerminal) -> [VTBlock] {
        var blocks: [VTBlock] = []
        var kept: [Entry] = []
        let latestStarted = entries.last(where: { $0.started != nil })
        for entry in entries {
            guard let prompt = Self.screenRow(entry.prompt) ?? (entry === latestStarted ? 0 : nil) else {
                entry.free()
                continue
            }
            kept.append(entry)
            blocks.append(
                VTBlock(
                    id: entry.id, command: entry.command, promptRow: prompt,
                    outputRow: entry.output.flatMap(Self.screenRow), started: entry.started,
                    finished: entry.finished, exitCode: entry.exitCode))
        }
        if kept.count != entries.count {
            entries = kept
            version += 1
        }
        return blocks
    }

    func output(of id: Int, until endRow: Int, terminal: GhosttyTerminal) -> String? {
        guard let entry = entries.first(where: { $0.id == id }), let output = entry.output else { return nil }
        var start = GhosttyGridRef()
        if let startRow = Self.screenRow(output) {
            guard endRow >= startRow, ghostty_tracked_grid_ref_snapshot(output, &start) == GHOSTTY_SUCCESS else {
                return ""
            }
        } else {
            var first = GhosttyPoint()
            first.tag = GHOSTTY_POINT_TAG_SCREEN
            first.value.coordinate = GhosttyPointCoordinate(x: 0, y: 0)
            guard ghostty_terminal_grid_ref(terminal, first, &start) == GHOSTTY_SUCCESS else { return nil }
        }
        var end = GhosttyGridRef()
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_SCREEN
        point.value.coordinate = GhosttyPointCoordinate(x: Self.columns(terminal) &- 1, y: UInt32(endRow))
        guard ghostty_terminal_grid_ref(terminal, point, &end) == GHOSTTY_SUCCESS else { return nil }
        return VTTerminal.format(GhosttySelection(start: start, end: end, rectangle: false), terminal: terminal)
    }

    func command(of id: Int) -> String? {
        entries.first(where: { $0.id == id })?.command
    }

    private func startPrompt(terminal: GhosttyTerminal) {
        if let entry = entries.last, entry.output == nil {
            let current = Self.screenRow(entry.prompt)
            let cursor = Self.cursorScreenPoint(terminal).map { Int($0.y) }
            if current == nil || (cursor ?? Int.max) < (current ?? 0) {
                entry.prompt = Self.retrack(entry.prompt, terminal: terminal) ?? entry.prompt
            }
            return
        }
        guard let prompt = Self.retrack(nil, terminal: terminal) else { return }
        entries.append(Entry(id: nextID, prompt: prompt))
        nextID += 1
        while entries.count > Self.limit { entries.removeFirst().free() }
    }

    private static func typedCommand(_ entry: Entry, terminal: GhosttyTerminal) -> String {
        guard let input = entry.input, let start = screenPoint(input), let end = cursorScreenPoint(terminal) else {
            return ""
        }
        let width = Int(columns(terminal))
        var lines: [String] = [""]
        var position = (x: Int(start.x), y: Int(start.y))
        while position.y < Int(end.y) || (position.y == Int(end.y) && position.x < Int(end.x)) {
            if position.x >= width {
                if !rowWraps(y: position.y, terminal: terminal) { lines.append("") }
                position = (0, position.y + 1)
                continue
            }
            if let text = inputText(x: position.x, y: position.y, terminal: terminal) {
                lines[lines.count - 1] += text
            }
            position.x += 1
        }
        return
            lines
            .map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func gridRef(x: Int, y: Int, terminal: GhosttyTerminal) -> GhosttyGridRef? {
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_SCREEN
        point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: x), y: UInt32(clamping: y))
        var ref = GhosttyGridRef()
        return ghostty_terminal_grid_ref(terminal, point, &ref) == GHOSTTY_SUCCESS ? ref : nil
    }

    private static func inputText(x: Int, y: Int, terminal: GhosttyTerminal) -> String? {
        guard var ref = gridRef(x: x, y: y, terminal: terminal) else { return nil }
        var cell = GhosttyCell()
        guard ghostty_grid_ref_cell(&ref, &cell) == GHOSTTY_SUCCESS else { return nil }
        var semantic = GHOSTTY_CELL_SEMANTIC_OUTPUT
        var wide = GHOSTTY_CELL_WIDE_NARROW
        _ = ghostty_cell_get(cell, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &semantic)
        _ = ghostty_cell_get(cell, GHOSTTY_CELL_DATA_WIDE, &wide)
        guard semantic == GHOSTTY_CELL_SEMANTIC_INPUT,
            wide != GHOSTTY_CELL_WIDE_SPACER_TAIL, wide != GHOSTTY_CELL_WIDE_SPACER_HEAD
        else { return nil }
        var codepoints = [UInt32](repeating: 0, count: 16)
        var count = 0
        guard ghostty_grid_ref_graphemes(&ref, &codepoints, codepoints.count, &count) == GHOSTTY_SUCCESS, count > 0
        else { return " " }
        var text = ""
        for value in codepoints.prefix(count) {
            if let scalar = Unicode.Scalar(value) { text.unicodeScalars.append(scalar) }
        }
        return text
    }

    private static func rowWraps(y: Int, terminal: GhosttyTerminal) -> Bool {
        guard var ref = gridRef(x: 0, y: y, terminal: terminal) else { return false }
        var row = GhosttyRow()
        var wraps = false
        guard ghostty_grid_ref_row(&ref, &row) == GHOSTTY_SUCCESS else { return false }
        _ = ghostty_row_get(row, GHOSTTY_ROW_DATA_WRAP, &wraps)
        return wraps
    }

    private static func screenPoint(_ ref: GhosttyTrackedGridRef) -> GhosttyPointCoordinate? {
        var coordinate = GhosttyPointCoordinate()
        guard ghostty_tracked_grid_ref_point(ref, GHOSTTY_POINT_TAG_SCREEN, &coordinate) == GHOSTTY_SUCCESS else {
            return nil
        }
        return coordinate
    }

    private static func cursorScreenPoint(_ terminal: GhosttyTerminal) -> GhosttyPointCoordinate? {
        var ref = GhosttyGridRef()
        guard ghostty_terminal_grid_ref(terminal, cursorPoint(terminal), &ref) == GHOSTTY_SUCCESS else { return nil }
        var coordinate = GhosttyPointCoordinate()
        guard
            ghostty_terminal_point_from_grid_ref(terminal, &ref, GHOSTTY_POINT_TAG_SCREEN, &coordinate)
                == GHOSTTY_SUCCESS
        else { return nil }
        return coordinate
    }

    private static func retrack(_ ref: GhosttyTrackedGridRef?, terminal: GhosttyTerminal) -> GhosttyTrackedGridRef? {
        let point = cursorPoint(terminal)
        if let ref, ghostty_tracked_grid_ref_set(ref, terminal, point) == GHOSTTY_SUCCESS { return ref }
        var tracked: GhosttyTrackedGridRef?
        guard ghostty_terminal_grid_ref_track(terminal, point, &tracked) == GHOSTTY_SUCCESS, let tracked else {
            return ref
        }
        ghostty_tracked_grid_ref_free(ref)
        return tracked
    }

    private static func cursorPoint(_ terminal: GhosttyTerminal) -> GhosttyPoint {
        var x: UInt16 = 0
        var y: UInt16 = 0
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_ACTIVE
        point.value.coordinate = GhosttyPointCoordinate(x: x, y: UInt32(y))
        return point
    }

    private static func screenRow(_ ref: GhosttyTrackedGridRef) -> Int? {
        screenPoint(ref).map { Int($0.y) }
    }

    private static func columns(_ terminal: GhosttyTerminal) -> UInt16 {
        var columns: UInt16 = 0
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_COLS, &columns)
        return columns
    }

    static func isAlternateScreen(_ terminal: GhosttyTerminal) -> Bool {
        var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)
        return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }
}
