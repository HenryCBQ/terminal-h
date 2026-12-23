import Foundation

public enum CSVParser {
    static let candidateDelimiters: [UInt8] = [
        UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "\t"), UInt8(ascii: "|"),
    ]
    static let detectionLineLimit = 20
    static let detectionByteLimit = 64 * 1024

    private static let quote = UInt8(ascii: "\"")
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")
    private static let comma = UInt8(ascii: ",")
    private static let semicolon = UInt8(ascii: ";")
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    public static func detectDelimiter(in sample: String) -> Character {
        var text = sample
        let byte = text.withUTF8 { detectDelimiterByte(in: UnsafeBufferPointer(rebasing: $0[bodyStart(of: $0)...])) }
        return Character(Unicode.Scalar(byte))
    }

    public static func parse(_ text: String, delimiter: Character? = nil) -> CSVDocument {
        var text = text
        return text.withUTF8 { buffer in
            parse(bytes: UnsafeBufferPointer(rebasing: buffer[bodyStart(of: buffer)...]), delimiter: delimiter)
        }
    }

    public static func parse(data: Data, delimiter: Character? = nil) -> CSVDocument {
        parse(decodeText(data), delimiter: delimiter)
    }

    public static func serialize(_ document: CSVDocument) -> String {
        let delimiter = String(document.delimiter)
        let lineEnding = document.lineEnding.text
        var output = ""
        for row in document.rows {
            output += row.map { quotedIfNeeded($0, delimiter: document.delimiter) }.joined(separator: delimiter)
            output += lineEnding
        }
        return output
    }

    static func decodeText(_ data: Data) -> String {
        TextFileCodec.decodeText(data).text
    }

    private static func quotedIfNeeded(_ field: String, delimiter: Character) -> String {
        let delimiterByte = delimiter.asciiValue ?? comma
        let needsQuotes = field.utf8.contains {
            $0 == delimiterByte || $0 == quote || $0 == lineFeed || $0 == carriageReturn
        }
        guard needsQuotes else { return field }
        var bytes: [UInt8] = [quote]
        bytes.reserveCapacity(field.utf8.count + 2)
        for byte in field.utf8 {
            if byte == quote { bytes.append(quote) }
            bytes.append(byte)
        }
        bytes.append(quote)
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func bodyStart(of buffer: UnsafeBufferPointer<UInt8>) -> Int {
        guard buffer.count >= byteOrderMark.count else { return 0 }
        return zip(buffer, byteOrderMark).allSatisfy { $0 == $1 } ? byteOrderMark.count : 0
    }

    private static func delimiterByte(for delimiter: Character?, in bytes: UnsafeBufferPointer<UInt8>) -> UInt8 {
        if let delimiter {
            return delimiter.asciiValue ?? comma
        }
        return detectDelimiterByte(in: bytes)
    }

    static func detectDelimiterByte(in bytes: UnsafeBufferPointer<UInt8>) -> UInt8 {
        let counts = delimiterCountsPerLine(in: bytes)
        var best: (delimiter: UInt8, consistent: Int, perLine: Int)?
        for (index, delimiter) in candidateDelimiters.enumerated() {
            let lineCounts = counts.map { $0[index] }
            guard let typical = mostFrequentPositive(lineCounts) else { continue }
            if let current = best, (current.consistent, current.perLine) >= (typical.lines, typical.count) {
                continue
            }
            best = (delimiter, typical.lines, typical.count)
        }
        guard let best, best.delimiter == comma, commasAreDecimal(counts),
            let semicolonIndex = candidateDelimiters.firstIndex(of: semicolon),
            let semicolons = mostFrequentPositive(counts.map { $0[semicolonIndex] }),
            semicolons.lines >= best.consistent
        else { return best?.delimiter ?? comma }
        return semicolon
    }

    private static func commasAreDecimal(_ counts: [[Int]]) -> Bool {
        guard let commaIndex = candidateDelimiters.firstIndex(of: comma) else { return false }
        return counts.allSatisfy { $0[commaIndex] == $0[candidateDelimiters.count] }
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) }

    private static func mostFrequentPositive(_ counts: [Int]) -> (count: Int, lines: Int)? {
        var frequency: [Int: Int] = [:]
        for count in counts where count > 0 {
            frequency[count, default: 0] += 1
        }
        return frequency.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { ($0.key, $0.value) }
    }

    private static func delimiterCountsPerLine(in bytes: UnsafeBufferPointer<UInt8>) -> [[Int]] {
        let limit = min(bytes.count, detectionByteLimit)
        var lines: [[Int]] = []
        var current = [Int](repeating: 0, count: candidateDelimiters.count + 1)
        var lineHasContent = false
        var insideQuotes = false
        var index = 0
        while index < limit && lines.count < detectionLineLimit {
            let byte = bytes[index]
            index += 1
            if byte == quote {
                insideQuotes.toggle()
                lineHasContent = true
                continue
            }
            if insideQuotes { continue }
            if byte == lineFeed || byte == carriageReturn {
                if lineHasContent { lines.append(current) }
                current = [Int](repeating: 0, count: candidateDelimiters.count + 1)
                lineHasContent = false
                continue
            }
            lineHasContent = true
            if let position = candidateDelimiters.firstIndex(of: byte) {
                current[position] += 1
                if byte == comma, index >= 2, index < limit, isDigit(bytes[index - 2]), isDigit(bytes[index]) {
                    current[candidateDelimiters.count] += 1
                }
            }
        }
        let reachedEnd = index >= bytes.count
        if lineHasContent && (reachedEnd || lines.isEmpty) {
            lines.append(current)
        }
        return lines
    }

    private static func detectLineEnding(in bytes: UnsafeBufferPointer<UInt8>) -> CSVLineEnding {
        var insideQuotes = false
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == quote {
                insideQuotes.toggle()
            } else if !insideQuotes && byte == lineFeed {
                return .lf
            } else if !insideQuotes && byte == carriageReturn {
                return index + 1 < bytes.count && bytes[index + 1] == lineFeed ? .crlf : .cr
            }
        }
        return .lf
    }

    private static func parse(bytes: UnsafeBufferPointer<UInt8>, delimiter: Character?) -> CSVDocument {
        let separator = delimiterByte(for: delimiter, in: bytes)
        let lineEnding = detectLineEnding(in: bytes)
        var reader = FieldReader(bytes: bytes, separator: separator)
        let rows = reader.readRows()
        return CSVDocument(rows: rows, delimiter: Character(Unicode.Scalar(separator)), lineEnding: lineEnding)
    }

    private struct FieldReader {
        let bytes: UnsafeBufferPointer<UInt8>
        let separator: UInt8
        var position = 0
        var scratch: [UInt8] = []

        init(bytes: UnsafeBufferPointer<UInt8>, separator: UInt8) {
            self.bytes = bytes
            self.separator = separator
        }

        mutating func readRows() -> [[String]] {
            var rows: [[String]] = []
            var row: [String] = []
            let count = bytes.count
            while position < count {
                let field = readField()
                row.append(field)
                guard position < count else { break }
                let terminator = bytes[position]
                position += 1
                if terminator == separator {
                    if position == count { row.append("") }
                    continue
                }
                if terminator == CSVParser.carriageReturn && position < count && bytes[position] == CSVParser.lineFeed {
                    position += 1
                }
                rows.append(row)
                row = []
            }
            if !row.isEmpty { rows.append(row) }
            return rows
        }

        private func isTerminator(_ byte: UInt8) -> Bool {
            byte == separator || byte == CSVParser.lineFeed || byte == CSVParser.carriageReturn
        }

        private mutating func readField() -> String {
            if bytes[position] == CSVParser.quote {
                return readQuotedField()
            }
            let start = position
            while position < bytes.count && !isTerminator(bytes[position]) {
                position += 1
            }
            return string(from: start, to: position)
        }

        private func string(from start: Int, to end: Int) -> String {
            guard end > start else { return "" }
            return String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
        }

        private mutating func readQuotedField() -> String {
            position += 1
            let start = position
            let count = bytes.count
            while position < count && bytes[position] != CSVParser.quote {
                position += 1
            }
            let closesCleanly = position + 1 >= count || isTerminator(bytes[position + 1])
            if position >= count || closesCleanly {
                let field = string(from: start, to: position)
                position = min(position + 1, count)
                return field
            }
            scratch.removeAll(keepingCapacity: true)
            scratch.append(contentsOf: UnsafeBufferPointer(rebasing: bytes[start..<position]))
            var insideQuotes = true
            while position < count {
                let byte = bytes[position]
                if insideQuotes {
                    if byte == CSVParser.quote {
                        if position + 1 < count && bytes[position + 1] == CSVParser.quote {
                            scratch.append(CSVParser.quote)
                            position += 2
                            continue
                        }
                        insideQuotes = false
                    } else {
                        scratch.append(byte)
                    }
                    position += 1
                    continue
                }
                if isTerminator(byte) { break }
                if byte == CSVParser.quote {
                    insideQuotes = true
                } else {
                    scratch.append(byte)
                }
                position += 1
            }
            return String(decoding: scratch, as: UTF8.self)
        }
    }
}
