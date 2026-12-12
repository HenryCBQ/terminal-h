import Foundation

struct ShellScanner {
    private enum Context {
        case substitution
        case subshell
        case backtick
    }

    private enum Pending {
        case none
        case redirectTarget
        case heredocDelimiter(stripTabs: Bool)
        case optionArgument
    }

    private struct Segment {
        let kind: TokenKind?
        let range: Range<Int>
    }

    private struct Heredoc {
        let delimiter: [UInt16]
        let stripTabs: Bool
    }

    private static let keywords = WordTable([
        (
            .keyword,
            "if then else elif fi case esac for select while until do done in function time coproc { } ! [[ ]] "
                + "repeat foreach end"
        )
    ])
    private static let keywordsKeepingCommand: Set<String> = [
        "if", "then", "else", "elif", "do", "while", "until", "time", "coproc", "{", "!", "repeat",
    ]
    private static let keywordsIntroducingIn: Set<String> = ["for", "select", "case", "foreach"]
    private static let precommands: [String: Set<String>] = [
        "sudo": ["-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-U"], "doas": ["-u", "-C"],
        "env": ["-u", "-C", "-P", "-S"], "nice": ["-n"], "nohup": [], "exec": ["-a"], "command": [],
        "builtin": [], "noglob": [], "nocorrect": [],
    ]

    private let units: [UInt16]
    private let cursor: LineCursor
    private var tokens = TokenList()
    private(set) var commands: [Range<Int>] = []
    private var expectCommand = true
    private var precommand: Set<String>?
    private var lastKeyword = ""
    private var contexts: [Context] = []
    private var pending = Pending.none
    private var heredocs: [Heredoc] = []

    private init(units: [UInt16]) {
        self.units = units
        self.cursor = LineCursor(units: units, end: units.count)
    }

    static func scan(_ units: [UInt16]) -> (tokens: [SyntaxToken], commands: [Range<Int>]) {
        var scanner = ShellScanner(units: units)
        scanner.run()
        return (scanner.tokens.tokens, scanner.commands)
    }

    private mutating func run() {
        let count = units.count
        var index = 0
        while index < count {
            let unit = units[index]
            switch unit {
            case CodeUnit.space, CodeUnit.tab, CodeUnit.carriageReturn:
                index += 1
            case CodeUnit.newline:
                index = heredocs.isEmpty ? index + 1 : heredocBodies(from: index + 1)
                commandBoundary()
            case CodeUnit.backslash where index + 1 < count && units[index + 1] == CodeUnit.newline:
                index += 2
            case CodeUnit.hash where isWordStart(index):
                let end = cursor.lineEnd(from: index)
                tokens.add(.comment, index, end)
                index = end
            case CodeUnit.pipe, CodeUnit.semicolon:
                index = controlOperator(at: index)
            case CodeUnit.ampersand:
                index = ampersand(at: index)
            case CodeUnit.less, CodeUnit.greater:
                index = redirect(at: index, tokenStart: index)
            case CodeUnit.openParen:
                index = openParen(at: index)
            case CodeUnit.closeParen:
                closeParen(at: index)
                index += 1
            case CodeUnit.backtick:
                backtick(at: index)
                index += 1
            default:
                index = word(at: index)
            }
        }
    }

    private func isWordStart(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        switch units[index - 1] {
        case CodeUnit.space, CodeUnit.tab, CodeUnit.newline, CodeUnit.semicolon, CodeUnit.pipe, CodeUnit.ampersand,
            CodeUnit.openParen, CodeUnit.closeParen:
            return true
        default:
            return false
        }
    }

    private mutating func commandBoundary() {
        expectCommand = true
        precommand = nil
        pending = .none
        lastKeyword = ""
    }

    private mutating func controlOperator(at index: Int) -> Int {
        var end = index + 1
        if end < units.count {
            let next = units[end]
            if next == units[index] || next == CodeUnit.ampersand
                || (units[index] == CodeUnit.semicolon && next == CodeUnit.pipe)
            {
                end += 1
            }
        }
        tokens.add(.operator, index, end)
        commandBoundary()
        return end
    }

    private mutating func ampersand(at index: Int) -> Int {
        let count = units.count
        if index + 1 < count && units[index + 1] == CodeUnit.greater {
            var end = index + 2
            if end < count && units[end] == CodeUnit.greater { end += 1 }
            tokens.add(.operator, index, end)
            pending = .redirectTarget
            return end
        }
        let end = index + 1 < count && units[index + 1] == CodeUnit.ampersand ? index + 2 : index + 1
        tokens.add(.operator, index, end)
        commandBoundary()
        return end
    }

    private mutating func redirect(at index: Int, tokenStart: Int) -> Int {
        let count = units.count
        let first = units[index]
        var end = index + 1
        if end < count && units[end] == CodeUnit.openParen {
            tokens.add(.variable, tokenStart, end + 1)
            contexts.append(.substitution)
            commandBoundary()
            return end + 1
        }
        var isHeredoc = false
        var stripTabs = false
        if first == CodeUnit.less && end < count && units[end] == CodeUnit.less {
            end += 1
            if end < count && units[end] == CodeUnit.less {
                end += 1
            } else {
                isHeredoc = true
                if end < count && units[end] == CodeUnit.minus {
                    stripTabs = true
                    end += 1
                }
            }
        } else if end < count
            && (units[end] == CodeUnit.greater || units[end] == CodeUnit.ampersand || units[end] == CodeUnit.pipe)
        {
            end += 1
        }
        if units[end - 1] == CodeUnit.ampersand {
            var target = end
            while target < count && (CodeUnit.isDigit(units[target]) || units[target] == CodeUnit.minus) {
                target += 1
            }
            if target > end {
                tokens.add(.operator, tokenStart, target)
                return target
            }
        }
        tokens.add(.operator, tokenStart, end)
        pending = isHeredoc ? .heredocDelimiter(stripTabs: stripTabs) : .redirectTarget
        return end
    }

    private mutating func openParen(at index: Int) -> Int {
        if expectCommand && index + 1 < units.count && units[index + 1] == CodeUnit.openParen {
            let end = cursor.balancedEnd(
                from: index, open: CodeUnit.openParen, close: CodeUnit.closeParen, limit: units.count)
            expectCommand = false
            return end
        }
        contexts.append(.subshell)
        commandBoundary()
        return index + 1
    }

    private mutating func closeParen(at index: Int) {
        guard let context = contexts.popLast() else {
            commandBoundary()
            return
        }
        if context == .substitution { tokens.add(.variable, index, index + 1) }
        expectCommand = false
        precommand = nil
    }

    private mutating func backtick(at index: Int) {
        tokens.add(.variable, index, index + 1)
        if contexts.last == .backtick {
            contexts.removeLast()
            expectCommand = false
            precommand = nil
        } else {
            contexts.append(.backtick)
            commandBoundary()
        }
    }

    private func isWordTerminator(_ unit: UInt16) -> Bool {
        switch unit {
        case CodeUnit.space, CodeUnit.tab, CodeUnit.newline, CodeUnit.carriageReturn, CodeUnit.semicolon,
            CodeUnit.pipe, CodeUnit.ampersand, CodeUnit.less, CodeUnit.greater, CodeUnit.openParen,
            CodeUnit.closeParen, CodeUnit.backtick:
            return true
        default:
            return false
        }
    }

    private mutating func word(at start: Int) -> Int {
        let count = units.count
        var digitsEnd = start
        while digitsEnd < count && CodeUnit.isDigit(units[digitsEnd]) { digitsEnd += 1 }
        if digitsEnd > start && digitsEnd < count
            && (units[digitsEnd] == CodeUnit.less || units[digitsEnd] == CodeUnit.greater)
        {
            return redirect(at: digitsEnd, tokenStart: start)
        }
        var segments: [Segment] = []
        var plainStart = start
        var index = start
        var opensSubstitution = false
        func flushPlain(_ end: Int) {
            if end > plainStart { segments.append(Segment(kind: nil, range: plainStart..<end)) }
        }
        while index < count {
            let unit = units[index]
            if isWordTerminator(unit) {
                if unit == CodeUnit.openParen && index > start && units[index - 1] == CodeUnit.equals {
                    index = cursor.balancedEnd(
                        from: index, open: CodeUnit.openParen, close: CodeUnit.closeParen, limit: count)
                    continue
                }
                break
            }
            switch unit {
            case CodeUnit.backslash:
                index = min(index + 2, count)
            case CodeUnit.singleQuote:
                flushPlain(index)
                let end = cursor.quotedEnd(from: index, quote: unit, limit: count, escapes: false, multiline: true)
                segments.append(Segment(kind: .string, range: index..<end))
                index = end
                plainStart = end
            case CodeUnit.doubleQuote:
                flushPlain(index)
                index = doubleQuoted(at: index, tokenStart: index, into: &segments)
                plainStart = index
            case CodeUnit.dollar:
                let next: UInt16 = index + 1 < count ? units[index + 1] : 0
                if next == CodeUnit.singleQuote {
                    flushPlain(index)
                    let end = cursor.quotedEnd(
                        from: index + 1, quote: next, limit: count, escapes: true, multiline: true)
                    segments.append(Segment(kind: .string, range: index..<end))
                    index = end
                    plainStart = end
                } else if next == CodeUnit.doubleQuote {
                    flushPlain(index)
                    index = doubleQuoted(at: index + 1, tokenStart: index, into: &segments)
                    plainStart = index
                } else if next == CodeUnit.openParen
                    && (index + 2 >= count || units[index + 2] != CodeUnit.openParen)
                {
                    opensSubstitution = true
                } else if let end = cursor.dollarExpansionEnd(at: index, limit: count) {
                    flushPlain(index)
                    segments.append(Segment(kind: .variable, range: index..<end))
                    index = end
                    plainStart = end
                } else {
                    index += 1
                }
            default:
                index += 1
            }
            if opensSubstitution { break }
        }
        flushPlain(index)
        if !segments.isEmpty { classify(segments, start: start, end: index) }
        if opensSubstitution {
            tokens.add(.variable, index, index + 2)
            contexts.append(.substitution)
            commandBoundary()
            return index + 2
        }
        return max(index, start + 1)
    }

    private func doubleQuoted(at quote: Int, tokenStart: Int, into segments: inout [Segment]) -> Int {
        let count = units.count
        var stringStart = tokenStart
        var index = quote + 1
        while index < count {
            let unit = units[index]
            if unit == CodeUnit.backslash {
                index += 2
                continue
            }
            if unit == CodeUnit.doubleQuote {
                index += 1
                break
            }
            var expansionEnd: Int?
            if unit == CodeUnit.dollar {
                expansionEnd = cursor.dollarExpansionEnd(at: index, limit: count)
            } else if unit == CodeUnit.backtick {
                expansionEnd = cursor.quotedEnd(
                    from: index, quote: CodeUnit.backtick, limit: count, escapes: true, multiline: true)
            }
            if let end = expansionEnd {
                if index > stringStart { segments.append(Segment(kind: .string, range: stringStart..<index)) }
                segments.append(Segment(kind: .variable, range: index..<end))
                index = end
                stringStart = end
                continue
            }
            index += 1
        }
        let end = min(index, count)
        if end > stringStart { segments.append(Segment(kind: .string, range: stringStart..<end)) }
        return end
    }

    private mutating func classify(_ segments: [Segment], start: Int, end: Int) {
        let text = String(decoding: units[start..<end], as: UTF16.self)
        let isPlain = segments.count == 1 && segments[0].kind == nil
        switch pending {
        case .redirectTarget, .optionArgument:
            pending = .none
            emit(segments, plainKind: nil)
            return
        case .heredocDelimiter(let stripTabs):
            pending = .none
            let delimiter = text.filter { $0 != "'" && $0 != "\"" && $0 != "\\" }
            heredocs.append(Heredoc(delimiter: Array(delimiter.utf16), stripTabs: stripTabs))
            tokens.add(.string, start, end)
            return
        case .none:
            break
        }
        if isPlain && Self.keywords.kind(of: units, start, end) != nil && isKeywordPosition(text) {
            tokens.add(.keyword, start, end)
            lastKeyword = text
            expectCommand = Self.keywordsKeepingCommand.contains(text)
            return
        }
        if expectCommand {
            commandWord(segments, text: text, isPlain: isPlain, start: start, end: end)
            return
        }
        if lastKeyword == "function" && isPlain {
            tokens.add(.function, start, end)
            lastKeyword = ""
            return
        }
        if let first = segments.first, first.kind == nil, units[first.range.lowerBound] == CodeUnit.minus,
            end - start > 1
        {
            emit(segments, plainKind: .property)
        } else if isPlain && isNumber(start, end) {
            tokens.add(.number, start, end)
        } else {
            emit(segments, plainKind: nil)
        }
    }

    private func isKeywordPosition(_ text: String) -> Bool {
        if text == "{" || text == "}" || text == "]]" { return true }
        if text == "in" { return !expectCommand && Self.keywordsIntroducingIn.contains(lastKeyword) }
        return expectCommand
    }

    private mutating func commandWord(_ segments: [Segment], text: String, isPlain: Bool, start: Int, end: Int) {
        if let assignment = assignmentNameEnd(segments) {
            tokens.add(.variable, start, assignment)
            emit(
                segments.map { segment in
                    guard segment.range.lowerBound < assignment else { return segment }
                    return Segment(kind: segment.kind, range: assignment..<segment.range.upperBound)
                }, plainKind: nil)
            return
        }
        if let options = precommand, isPlain, text.hasPrefix("-") {
            tokens.add(.property, start, end)
            if options.contains(text) { pending = .optionArgument }
            return
        }
        if isPlain {
            tokens.add(.function, start, end)
            commands.append(start..<end)
            precommand = Self.precommands[text]
            expectCommand = precommand != nil
            return
        }
        emit(segments, plainKind: .function)
        expectCommand = false
        precommand = nil
    }

    private func assignmentNameEnd(_ segments: [Segment]) -> Int? {
        guard let first = segments.first, first.kind == nil else { return nil }
        let start = first.range.lowerBound
        guard CodeUnit.isIdentifierStart(units[start]) else { return nil }
        var index = cursor.identifierEnd(from: start, limit: first.range.upperBound)
        if index < first.range.upperBound && units[index] == CodeUnit.plus { index += 1 }
        guard index < first.range.upperBound && units[index] == CodeUnit.equals else { return nil }
        return index
    }

    private mutating func emit(_ segments: [Segment], plainKind: TokenKind?) {
        for segment in segments {
            guard let kind = segment.kind ?? plainKind else { continue }
            tokens.add(kind, segment.range.lowerBound, segment.range.upperBound)
        }
    }

    private func isNumber(_ start: Int, _ end: Int) -> Bool {
        guard CodeUnit.isDigit(units[start]) else { return false }
        for index in start..<end where !CodeUnit.isDigit(units[index]) && units[index] != CodeUnit.dot {
            return false
        }
        return true
    }

    private mutating func heredocBodies(from start: Int) -> Int {
        let count = units.count
        var lineStart = start
        let bodyStart = start
        for heredoc in heredocs {
            while lineStart < count {
                let lineEnd = cursor.lineEnd(from: lineStart)
                var contentStart = lineStart
                if heredoc.stripTabs {
                    while contentStart < lineEnd && units[contentStart] == CodeUnit.tab { contentStart += 1 }
                }
                let matches =
                    lineEnd - contentStart == heredoc.delimiter.count
                    && cursor.hasPrefix(heredoc.delimiter, at: contentStart, limit: lineEnd)
                lineStart = min(lineEnd + 1, count)
                if matches { break }
            }
        }
        heredocs.removeAll()
        let bodyEnd =
            lineStart > bodyStart && lineStart <= count && units[lineStart - 1] == CodeUnit.newline
            ? lineStart - 1 : lineStart
        tokens.add(.string, bodyStart, bodyEnd)
        return lineStart
    }
}
