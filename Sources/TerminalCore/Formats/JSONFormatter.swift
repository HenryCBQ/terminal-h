import Foundation

public struct JSONIssue: Equatable, Sendable, Error {
    public let line: Int
    public let column: Int
    public let message: String

    public init(line: Int, column: Int, message: String) {
        self.line = line
        self.column = column
        self.message = message
    }
}

public enum JSONFormatter {
    public static func validate(_ text: String) -> JSONIssue? {
        if case .failure(let issue) = parse(text) { return issue }
        return nil
    }

    public static func pretty(_ text: String, indent: Int = 2) -> Result<String, JSONIssue> {
        parse(text).map { JSONWriter.write($0, indentWidth: max(0, indent), pretty: true) }
    }

    public static func minified(_ text: String) -> Result<String, JSONIssue> {
        parse(text).map { JSONWriter.write($0, indentWidth: 0, pretty: false) }
    }

    private static func parse(_ text: String) -> Result<[JSONEvent], JSONIssue> {
        var parser = JSONParser(bytes: Array(text.utf8))
        do {
            return .success(try parser.document())
        } catch let failure as JSONParser.Failure {
            return .failure(parser.issue(for: failure))
        } catch {
            return .failure(JSONIssue(line: 1, column: 1, message: JSONParser.Message.expectedValue))
        }
    }
}

enum JSONEvent {
    case open(isObject: Bool)
    case close(isObject: Bool, isEmpty: Bool)
    case key(ArraySlice<UInt8>)
    case scalar(ArraySlice<UInt8>)
}

struct JSONParser {
    enum Message {
        static let emptyDocument = "El documento está vacío"
        static let expectedValue = "Se esperaba un valor"
        static let expectedKey = "Se esperaba una clave entre comillas"
        static let expectedColon = "Se esperaba «:» después de la clave"
        static let missingSeparator = "Falta una coma o un cierre"
        static let trailingComma = "Sobra una coma antes del cierre"
        static let unterminatedString = "Cadena sin cerrar"
        static let controlCharacter = "Carácter de control sin escapar dentro de una cadena"
        static let invalidEscape = "Secuencia de escape no válida"
        static let invalidNumber = "Número no válido"
        static let unknownLiteral = "Valor no reconocido"
        static let trailingText = "Texto inesperado después del final"
    }

    struct Failure: Error {
        let offset: Int
        let message: String
    }

    private enum Byte {
        static let tab: UInt8 = 0x09
        static let newline: UInt8 = 0x0A
        static let carriageReturn: UInt8 = 0x0D
        static let space: UInt8 = 0x20
        static let quote: UInt8 = 0x22
        static let plus: UInt8 = 0x2B
        static let comma: UInt8 = 0x2C
        static let minus: UInt8 = 0x2D
        static let dot: UInt8 = 0x2E
        static let zero: UInt8 = 0x30
        static let nine: UInt8 = 0x39
        static let colon: UInt8 = 0x3A
        static let openBracket: UInt8 = 0x5B
        static let backslash: UInt8 = 0x5C
        static let closeBracket: UInt8 = 0x5D
        static let lowerE: UInt8 = 0x65
        static let lowerU: UInt8 = 0x75
        static let openBrace: UInt8 = 0x7B
        static let closeBrace: UInt8 = 0x7D
        static let firstPrintable: UInt8 = 0x20
        static let continuationMask: UInt8 = 0xC0
        static let continuationTag: UInt8 = 0x80
        static let caseBit: UInt8 = 0x20
        static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        static let simpleEscapes: Set<UInt8> = Set("\"\\/bfnrt".utf8)
        static let literals: [[UInt8]] = [Array("true".utf8), Array("false".utf8), Array("null".utf8)]
    }

    private static let unicodeEscapeDigits = 4

    private let bytes: [UInt8]
    private var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
        if bytes.starts(with: Byte.byteOrderMark) { position = Byte.byteOrderMark.count }
    }

    mutating func document() throws -> [JSONEvent] {
        skipWhitespace()
        guard position < bytes.count else { throw Failure(offset: position, message: Message.emptyDocument) }
        var events: [JSONEvent] = []
        var containers: [Bool] = []
        repeat {
            try value(into: &events, containers: &containers)
            try afterValue(into: &events, containers: &containers)
        } while !containers.isEmpty
        skipWhitespace()
        guard position == bytes.count else { throw Failure(offset: position, message: Message.trailingText) }
        return events
    }

    func issue(for failure: Failure) -> JSONIssue {
        let offset = min(failure.offset, bytes.count)
        var line = 1
        var column = 1
        var index = bytes.starts(with: Byte.byteOrderMark) ? Byte.byteOrderMark.count : 0
        while index < offset {
            let byte = bytes[index]
            if byte == Byte.newline {
                line += 1
                column = 1
            } else if byte & Byte.continuationMask != Byte.continuationTag {
                column += 1
            }
            index += 1
        }
        return JSONIssue(line: line, column: column, message: failure.message)
    }

    private mutating func skipWhitespace() {
        while position < bytes.count {
            switch bytes[position] {
            case Byte.space, Byte.tab, Byte.newline, Byte.carriageReturn: position += 1
            default: return
            }
        }
    }

    private mutating func value(into events: inout [JSONEvent], containers: inout [Bool]) throws {
        while true {
            guard position < bytes.count else { throw Failure(offset: position, message: Message.expectedValue) }
            let byte = bytes[position]
            guard byte == Byte.openBrace || byte == Byte.openBracket else {
                events.append(.scalar(try scalar()))
                return
            }
            let isObject = byte == Byte.openBrace
            position += 1
            events.append(.open(isObject: isObject))
            skipWhitespace()
            if position < bytes.count && bytes[position] == (isObject ? Byte.closeBrace : Byte.closeBracket) {
                position += 1
                events.append(.close(isObject: isObject, isEmpty: true))
                return
            }
            containers.append(isObject)
            if isObject { try key(into: &events, isFirst: true) }
        }
    }

    private mutating func afterValue(into events: inout [JSONEvent], containers: inout [Bool]) throws {
        while let isObject = containers.last {
            skipWhitespace()
            guard position < bytes.count else { throw Failure(offset: position, message: Message.missingSeparator) }
            let byte = bytes[position]
            if byte == Byte.comma {
                position += 1
                skipWhitespace()
                if isObject {
                    try key(into: &events, isFirst: false)
                } else if position < bytes.count && bytes[position] == Byte.closeBracket {
                    throw Failure(offset: position, message: Message.trailingComma)
                }
                return
            }
            guard byte == (isObject ? Byte.closeBrace : Byte.closeBracket) else {
                throw Failure(offset: position, message: Message.missingSeparator)
            }
            position += 1
            containers.removeLast()
            events.append(.close(isObject: isObject, isEmpty: false))
        }
    }

    private mutating func key(into events: inout [JSONEvent], isFirst: Bool) throws {
        skipWhitespace()
        guard position < bytes.count && bytes[position] == Byte.quote else {
            let isTrailingComma = !isFirst && position < bytes.count && bytes[position] == Byte.closeBrace
            throw Failure(offset: position, message: isTrailingComma ? Message.trailingComma : Message.expectedKey)
        }
        events.append(.key(try string()))
        skipWhitespace()
        guard position < bytes.count && bytes[position] == Byte.colon else {
            throw Failure(offset: position, message: Message.expectedColon)
        }
        position += 1
        skipWhitespace()
    }

    private mutating func scalar() throws -> ArraySlice<UInt8> {
        switch bytes[position] {
        case Byte.quote: return try string()
        case Byte.minus, Byte.zero...Byte.nine: return try number()
        default: return try literal()
        }
    }

    private mutating func string() throws -> ArraySlice<UInt8> {
        let start = position
        position += 1
        while position < bytes.count {
            let byte = bytes[position]
            if byte == Byte.quote {
                position += 1
                return bytes[start..<position]
            }
            if byte == Byte.newline || byte == Byte.carriageReturn {
                throw Failure(offset: start, message: Message.unterminatedString)
            }
            if byte < Byte.firstPrintable {
                throw Failure(offset: position, message: Message.controlCharacter)
            }
            if byte == Byte.backslash {
                try escape()
            } else {
                position += 1
            }
        }
        throw Failure(offset: start, message: Message.unterminatedString)
    }

    private mutating func escape() throws {
        let start = position
        position += 1
        guard position < bytes.count else { throw Failure(offset: start, message: Message.invalidEscape) }
        let marker = bytes[position]
        if Byte.simpleEscapes.contains(marker) {
            position += 1
            return
        }
        guard marker == Byte.lowerU else { throw Failure(offset: start, message: Message.invalidEscape) }
        position += 1
        for _ in 0..<Self.unicodeEscapeDigits {
            guard position < bytes.count, CodeUnit.isHexDigit(UInt16(bytes[position])) else {
                throw Failure(offset: start, message: Message.invalidEscape)
            }
            position += 1
        }
    }

    private mutating func number() throws -> ArraySlice<UInt8> {
        let start = position
        if bytes[position] == Byte.minus { position += 1 }
        guard position < bytes.count && isDigit(bytes[position]) else {
            throw Failure(offset: start, message: Message.invalidNumber)
        }
        if bytes[position] == Byte.zero {
            position += 1
            if position < bytes.count && isDigit(bytes[position]) {
                throw Failure(offset: start, message: Message.invalidNumber)
            }
        } else {
            _ = digits()
        }
        if position < bytes.count && bytes[position] == Byte.dot {
            position += 1
            guard digits() > 0 else { throw Failure(offset: start, message: Message.invalidNumber) }
        }
        if position < bytes.count && bytes[position] | Byte.caseBit == Byte.lowerE {
            position += 1
            if position < bytes.count && (bytes[position] == Byte.plus || bytes[position] == Byte.minus) {
                position += 1
            }
            guard digits() > 0 else { throw Failure(offset: start, message: Message.invalidNumber) }
        }
        if position < bytes.count && isWordByte(bytes[position]) {
            throw Failure(offset: start, message: Message.invalidNumber)
        }
        return bytes[start..<position]
    }

    private func isDigit(_ byte: UInt8) -> Bool {
        byte >= Byte.zero && byte <= Byte.nine
    }

    private mutating func digits() -> Int {
        let start = position
        while position < bytes.count && isDigit(bytes[position]) { position += 1 }
        return position - start
    }

    private func isWordByte(_ byte: UInt8) -> Bool {
        CodeUnit.isIdentifierPart(UInt16(byte)) || byte == Byte.dot
    }

    private mutating func literal() throws -> ArraySlice<UInt8> {
        let start = position
        for literal in Byte.literals where bytes[position...].starts(with: literal) {
            let end = position + literal.count
            if end < bytes.count && isWordByte(bytes[end]) { break }
            position = end
            return bytes[start..<position]
        }
        throw Failure(offset: start, message: isWordByte(bytes[start]) ? Message.unknownLiteral : Message.expectedValue)
    }
}

enum JSONWriter {
    private static let maximumIndentLevel = 64

    private enum Byte {
        static let newline: UInt8 = 0x0A
        static let space: UInt8 = 0x20
        static let comma: UInt8 = 0x2C
        static let colon: UInt8 = 0x3A
        static let openBracket: UInt8 = 0x5B
        static let closeBracket: UInt8 = 0x5D
        static let openBrace: UInt8 = 0x7B
        static let closeBrace: UInt8 = 0x7D
    }

    static func write(_ events: [JSONEvent], indentWidth: Int, pretty: Bool) -> String {
        var output: [UInt8] = []
        var isFirstInContainer: [Bool] = []
        var followsKey = false
        func newline() {
            guard pretty else { return }
            output.append(Byte.newline)
            output.append(
                contentsOf: repeatElement(
                    Byte.space, count: min(isFirstInContainer.count, maximumIndentLevel) * indentWidth))
        }
        func beginItem() {
            guard let isFirst = isFirstInContainer.last else { return }
            if !isFirst { output.append(Byte.comma) }
            isFirstInContainer[isFirstInContainer.count - 1] = false
            newline()
        }
        func beginValue() {
            if followsKey {
                followsKey = false
            } else {
                beginItem()
            }
        }
        for event in events {
            switch event {
            case .open(let isObject):
                beginValue()
                output.append(isObject ? Byte.openBrace : Byte.openBracket)
                isFirstInContainer.append(true)
            case .close(let isObject, let isEmpty):
                isFirstInContainer.removeLast()
                if !isEmpty { newline() }
                output.append(isObject ? Byte.closeBrace : Byte.closeBracket)
            case .key(let raw):
                beginItem()
                output.append(contentsOf: raw)
                output.append(Byte.colon)
                if pretty { output.append(Byte.space) }
                followsKey = true
            case .scalar(let raw):
                beginValue()
                output.append(contentsOf: raw)
            }
        }
        return String(decoding: output, as: UTF8.self)
    }
}
