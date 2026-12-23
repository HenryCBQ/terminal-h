import Foundation

public struct MarkdownTaskMark: Equatable, Sendable {
    public let location: Int
    public let isChecked: Bool

    public var toggledText: String { isChecked ? " " : "x" }
}

public enum MarkdownTasks {
    private static let fenceLength = 3

    public static func marks(in text: String) -> [MarkdownTaskMark] {
        let units = Array(text.utf16)
        var marks: [MarkdownTaskMark] = []
        var fence: (marker: UInt16, length: Int)?
        var lineStart = 0
        while lineStart < units.count {
            var lineEnd = lineStart
            while lineEnd < units.count, units[lineEnd] != newline { lineEnd += 1 }
            let content = skipBlanks(units, from: lineStart, to: lineEnd)
            if let open = fence {
                let length = run(of: open.marker, in: units, from: content, to: lineEnd)
                if length >= open.length, skipBlanks(units, from: content + length, to: lineEnd) == lineEnd {
                    fence = nil
                }
            } else if content < lineEnd, units[content] == backtick || units[content] == tilde,
                case let length = run(of: units[content], in: units, from: content, to: lineEnd),
                length >= fenceLength,
                units[content] == tilde || !units[(content + length)..<lineEnd].contains(backtick)
            {
                fence = (units[content], length)
            } else if let mark = mark(in: units, from: content, to: lineEnd) {
                marks.append(mark)
            }
            lineStart = lineEnd + 1
        }
        return marks
    }

    private static let newline = UInt16(UInt8(ascii: "\n"))
    private static let space = UInt16(UInt8(ascii: " "))
    private static let carriageReturn = UInt16(UInt8(ascii: "\r"))
    private static let tab = UInt16(UInt8(ascii: "\t"))
    private static let backtick = UInt16(UInt8(ascii: "`"))
    private static let tilde = UInt16(UInt8(ascii: "~"))
    private static let quote = UInt16(UInt8(ascii: ">"))
    private static let bullets: Set<UInt16> = [
        UInt16(UInt8(ascii: "-")), UInt16(UInt8(ascii: "*")), UInt16(UInt8(ascii: "+")),
    ]
    private static let checks: Set<UInt16> = [UInt16(UInt8(ascii: "x")), UInt16(UInt8(ascii: "X"))]

    private static func skipBlanks(_ units: [UInt16], from start: Int, to end: Int) -> Int {
        var index = start
        while index < end, units[index] == space || units[index] == tab || units[index] == carriageReturn { index += 1 }
        return index
    }

    private static func run(of marker: UInt16, in units: [UInt16], from start: Int, to end: Int) -> Int {
        var index = start
        while index < end, units[index] == marker { index += 1 }
        return index - start
    }

    private static func mark(in units: [UInt16], from start: Int, to end: Int) -> MarkdownTaskMark? {
        var index = start
        while index < end, units[index] == quote { index = skipBlanks(units, from: index + 1, to: end) }
        guard index < end, bullets.contains(units[index]) else { return nil }
        let box = skipBlanks(units, from: index + 1, to: end)
        guard box > index + 1, box + 3 < end, units[box] == UInt16(UInt8(ascii: "[")),
            units[box + 2] == UInt16(UInt8(ascii: "]")),
            units[box + 3] == space
        else { return nil }
        if units[box + 1] == space { return MarkdownTaskMark(location: box + 1, isChecked: false) }
        return checks.contains(units[box + 1]) ? MarkdownTaskMark(location: box + 1, isChecked: true) : nil
    }
}
