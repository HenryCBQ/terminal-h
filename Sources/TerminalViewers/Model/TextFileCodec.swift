import Foundation

enum TextEncoding: Equatable {
    case utf8(byteOrderMark: Bool)
    case utf16LittleEndian
    case utf16BigEndian
    case latin1

    var displayName: String? {
        switch self {
        case .utf8: return nil
        case .utf16LittleEndian, .utf16BigEndian: return "UTF-16"
        case .latin1: return "ISO Latin 1"
        }
    }
}

enum LineEnding: Equatable {
    case lf
    case crlf
    case cr

    var separator: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    var displayName: String? {
        switch self {
        case .lf: return nil
        case .crlf: return "CRLF"
        case .cr: return "CR"
        }
    }
}

struct DecodedText: Equatable {
    let text: String
    let encoding: TextEncoding
    let lineEnding: LineEnding
}

enum TextFileCodec {
    private static let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    static func utf16ByteOrder(of data: Data) -> TextEncoding? {
        guard data.count >= 2 else { return nil }
        let first = data[data.startIndex]
        let second = data[data.startIndex + 1]
        if first == 0xFF && second == 0xFE { return .utf16LittleEndian }
        if first == 0xFE && second == 0xFF { return .utf16BigEndian }
        return nil
    }

    static func decode(_ data: Data) -> DecodedText {
        let (raw, encoding) = decodeRaw(data)
        let lineEnding = dominantLineEnding(in: raw)
        return DecodedText(text: normalized(raw, from: lineEnding), encoding: encoding, lineEnding: lineEnding)
    }

    static func encode(_ text: String, encoding: TextEncoding, lineEnding: LineEnding) -> (Data, TextEncoding) {
        let body = lineEnding == .lf ? text : text.replacingOccurrences(of: "\n", with: lineEnding.separator)
        switch encoding {
        case .utf8(let byteOrderMark):
            let bytes = Data(body.utf8)
            return (byteOrderMark ? Data(utf8ByteOrderMark) + bytes : bytes, encoding)
        case .utf16LittleEndian:
            return (Data([0xFF, 0xFE]) + (body.data(using: .utf16LittleEndian) ?? Data()), encoding)
        case .utf16BigEndian:
            return (Data([0xFE, 0xFF]) + (body.data(using: .utf16BigEndian) ?? Data()), encoding)
        case .latin1:
            if let data = body.data(using: .isoLatin1, allowLossyConversion: false) { return (data, encoding) }
            return (Data(body.utf8), .utf8(byteOrderMark: false))
        }
    }

    static func dominantLineEnding(in text: String) -> LineEnding {
        var lineFeeds = 0
        var carriageReturnLineFeeds = 0
        var carriageReturns = 0
        var previousWasCarriageReturn = false
        for unit in text.utf8 {
            if unit == lineFeed {
                if previousWasCarriageReturn {
                    carriageReturnLineFeeds += 1
                    carriageReturns -= 1
                } else {
                    lineFeeds += 1
                }
            } else if unit == carriageReturn {
                carriageReturns += 1
            }
            previousWasCarriageReturn = unit == carriageReturn
        }
        if carriageReturnLineFeeds > lineFeeds && carriageReturnLineFeeds >= carriageReturns { return .crlf }
        if carriageReturns > lineFeeds && carriageReturns > carriageReturnLineFeeds { return .cr }
        return .lf
    }

    private static func normalized(_ text: String, from lineEnding: LineEnding) -> String {
        switch lineEnding {
        case .lf: return text
        case .crlf: return text.replacingOccurrences(of: "\r\n", with: "\n")
        case .cr: return text.replacingOccurrences(of: "\r", with: "\n")
        }
    }

    private static func decodeRaw(_ data: Data) -> (String, TextEncoding) {
        if let byteOrder = utf16ByteOrder(of: data) {
            let body = data.dropFirst(2)
            let encoding: String.Encoding = byteOrder == .utf16LittleEndian ? .utf16LittleEndian : .utf16BigEndian
            if let text = String(data: body, encoding: encoding) { return (text, byteOrder) }
        }
        let hasByteOrderMark = data.starts(with: utf8ByteOrderMark)
        let body = hasByteOrderMark ? data.dropFirst(utf8ByteOrderMark.count) : data[...]
        if let text = String(data: body, encoding: .utf8) { return (text, .utf8(byteOrderMark: hasByteOrderMark)) }
        return (String(data: data, encoding: .isoLatin1) ?? "", .latin1)
    }
}
