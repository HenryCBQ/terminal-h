import Foundation

public enum PromptColor: Equatable, Sendable {
    case indexed(Int)
    case rgb(UInt32)
}

public struct PromptRun: Equatable, Sendable {
    public let text: String
    public let color: PromptColor?
    public let bold: Bool
    public let dim: Bool

    public init(text: String, color: PromptColor? = nil, bold: Bool = false, dim: Bool = false) {
        self.text = text
        self.color = color
        self.bold = bold
        self.dim = dim
    }
}

public enum PromptText {
    static let escape: Character = "\u{1B}"
    static let maximumMarkerLength = 2

    public static func context(from rendered: String) -> [PromptRun] {
        var lines = parse(rendered).splitLines()
        while let last = lines.last, isMarkerOrEmpty(last) { lines.removeLast() }
        guard !lines.isEmpty else { return [] }
        var runs: [PromptRun] = []
        for (index, line) in lines.enumerated() {
            if index > 0 { runs.append(PromptRun(text: "  ")) }
            runs.append(contentsOf: line)
        }
        return runs.trimmingWhitespace()
    }

    public static func replacing(branch old: String, with new: String, in runs: [PromptRun]) -> [PromptRun] {
        guard !old.isEmpty, !runs.contains(where: { lastWord(new, in: $0.text) != nil }),
            let index = runs.lastIndex(where: { lastWord(old, in: $0.text) != nil }),
            let range = lastWord(old, in: runs[index].text)
        else { return runs }
        var updated = runs
        let run = runs[index]
        updated[index] = PromptRun(
            text: run.text.replacingCharacters(in: range, with: new), color: run.color, bold: run.bold, dim: run.dim)
        return updated
    }

    private static func lastWord(_ word: String, in text: String) -> Range<String.Index>? {
        var searched = text.startIndex..<text.endIndex
        while let range = text.range(of: word, options: .backwards, range: searched) {
            let startsWord =
                range.lowerBound == text.startIndex || !isBranchPart(text[text.index(before: range.lowerBound)])
            let endsWord = range.upperBound == text.endIndex || !isBranchPart(text[range.upperBound])
            if startsWord, endsWord { return range }
            searched = text.startIndex..<range.lowerBound
        }
        return nil
    }

    private static func isBranchPart(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "-_/.".contains(character)
    }

    public static func parse(_ text: String) -> [PromptRun] {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
        var runs: [PromptRun] = []
        var state = Style()
        var buffer = ""
        var index = text.startIndex

        func flush() {
            guard !buffer.isEmpty else { return }
            runs.append(PromptRun(text: buffer, color: state.color, bold: state.bold, dim: state.dim))
            buffer = ""
        }

        while index < text.endIndex {
            let character = text[index]
            guard character == escape else {
                if character != "\r", !isInvisibleControl(character) { buffer.append(character) }
                index = text.index(after: index)
                continue
            }
            let next = text.index(after: index)
            guard next < text.endIndex else { break }
            switch text[next] {
            case "[":
                var end = text.index(after: next)
                while end < text.endIndex, !(text[end].asciiValue.map { (0x40...0x7E).contains($0) } ?? true) {
                    end = text.index(after: end)
                }
                guard end < text.endIndex else {
                    index = text.endIndex
                    continue
                }
                if text[end] == "m" {
                    flush()
                    state.apply(String(text[text.index(after: next)..<end]))
                }
                index = text.index(after: end)
            case "]":
                var end = text.index(after: next)
                while end < text.endIndex, text[end] != "\u{07}", text[end] != escape { end = text.index(after: end) }
                if end < text.endIndex, text[end] == escape { end = text.index(after: end) }
                index = end < text.endIndex ? text.index(after: end) : text.endIndex
            case "(", ")", "*", "+":
                let designator = text.index(after: next)
                index = designator < text.endIndex ? text.index(after: designator) : text.endIndex
            default:
                index = text.index(after: next)
            }
        }
        flush()
        return runs
    }

    private static func isInvisibleControl(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
        return scalar.value < 0x20 && scalar != "\n" && scalar != "\t"
    }

    private static func isMarkerOrEmpty(_ line: [PromptRun]) -> Bool {
        let visible = line.map(\.text).joined().trimmingCharacters(in: .whitespaces)
        return visible.count <= maximumMarkerLength
    }

    struct Style {
        var color: PromptColor?
        var bold = false
        var dim = false

        mutating func apply(_ parameters: String) {
            let codes = parameters.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            var position = 0
            while position < codes.count {
                let code = codes[position]
                switch code {
                case 0:
                    self = Style()
                case 1:
                    bold = true
                case 2:
                    dim = true
                case 22:
                    bold = false
                    dim = false
                case 30...37:
                    color = .indexed(code - 30)
                case 90...97:
                    color = .indexed(code - 90 + 8)
                case 39:
                    color = nil
                case 38:
                    if position + 2 < codes.count, codes[position + 1] == 5 {
                        color = .indexed(codes[position + 2])
                        position += 2
                    } else if position + 4 < codes.count, codes[position + 1] == 2 {
                        let red = UInt32(clamping: codes[position + 2])
                        let green = UInt32(clamping: codes[position + 3])
                        let blue = UInt32(clamping: codes[position + 4])
                        color = .rgb(min(red, 255) << 16 | min(green, 255) << 8 | min(blue, 255))
                        position += 4
                    }
                case 48:
                    if position + 1 < codes.count { position += codes[position + 1] == 5 ? 2 : 4 }
                default:
                    break
                }
                position += 1
            }
        }
    }
}

extension Array where Element == PromptRun {
    func splitLines() -> [[PromptRun]] {
        var lines: [[PromptRun]] = [[]]
        for run in self {
            let pieces = run.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (index, piece) in pieces.enumerated() {
                if index > 0 { lines.append([]) }
                if !piece.isEmpty {
                    lines[lines.count - 1].append(
                        PromptRun(text: String(piece), color: run.color, bold: run.bold, dim: run.dim))
                }
            }
        }
        return lines
    }

    func trimmingWhitespace() -> [PromptRun] {
        var runs = self
        while let first = runs.first, first.text.trimmingCharacters(in: .whitespaces).isEmpty { runs.removeFirst() }
        while let last = runs.last, last.text.trimmingCharacters(in: .whitespaces).isEmpty { runs.removeLast() }
        if let first = runs.first {
            runs[0] = PromptRun(
                text: String(first.text.drop(while: { $0 == " " })), color: first.color, bold: first.bold,
                dim: first.dim)
        }
        if let last = runs.last {
            var text = last.text
            while text.last == " " { text.removeLast() }
            runs[runs.count - 1] = PromptRun(text: text, color: last.color, bold: last.bold, dim: last.dim)
        }
        return runs
    }
}
