import Foundation

public enum TextEncoding: Equatable, Sendable {
    case utf8(byteOrderMark: Bool)
    case utf16LittleEndian
    case utf16BigEndian
    case windows1252
    case latin1

    public var displayName: String? {
        switch self {
        case .utf8: return nil
        case .utf16LittleEndian, .utf16BigEndian: return "UTF-16"
        case .windows1252: return "Windows-1252"
        case .latin1: return "ISO Latin 1"
        }
    }
}

public enum LineEnding: Equatable, Sendable {
    case lf
    case crlf
    case cr

    public var separator: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    public var displayName: String? {
        switch self {
        case .lf: return nil
        case .crlf: return "CRLF"
        case .cr: return "CR"
        }
    }
}

public struct DecodedText: Equatable, Sendable {
    public let text: String
    public let encoding: TextEncoding
    public let lineEnding: LineEnding

    public init(text: String, encoding: TextEncoding, lineEnding: LineEnding) {
        self.text = text
        self.encoding = encoding
        self.lineEnding = lineEnding
    }
}

public enum TextFileCodec {
    private static let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    public static func utf16ByteOrder(of data: Data) -> TextEncoding? {
        guard data.count >= 2 else { return nil }
        let first = data[data.startIndex]
        let second = data[data.startIndex + 1]
        if first == 0xFF && second == 0xFE { return .utf16LittleEndian }
        if first == 0xFE && second == 0xFF { return .utf16BigEndian }
        return nil
    }

    public static func decode(_ data: Data) -> DecodedText {
        let (raw, encoding) = decodeText(data)
        let lineEnding = dominantLineEnding(in: raw)
        return DecodedText(text: normalized(raw, from: lineEnding), encoding: encoding, lineEnding: lineEnding)
    }

    public static func encode(_ text: String, encoding: TextEncoding, lineEnding: LineEnding) -> Data? {
        let body = lineEnding == .lf ? text : text.replacingOccurrences(of: "\n", with: lineEnding.separator)
        switch encoding {
        case .utf8(let byteOrderMark):
            let bytes = Data(body.utf8)
            return byteOrderMark ? Data(utf8ByteOrderMark) + bytes : bytes
        case .utf16LittleEndian:
            return body.data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 }
        case .utf16BigEndian:
            return body.data(using: .utf16BigEndian).map { Data([0xFE, 0xFF]) + $0 }
        case .windows1252:
            return body.data(using: .windowsCP1252, allowLossyConversion: false)
        case .latin1:
            return body.data(using: .isoLatin1, allowLossyConversion: false)
        }
    }

    public static func canEncode(_ text: String, as encoding: TextEncoding) -> Bool {
        switch encoding {
        case .utf8, .utf16LittleEndian, .utf16BigEndian: return true
        case .windows1252: return text.canBeConverted(to: .windowsCP1252)
        case .latin1: return text.canBeConverted(to: .isoLatin1)
        }
    }

    public static func decodeText(_ data: Data) -> (text: String, encoding: TextEncoding) {
        if let byteOrder = utf16ByteOrder(of: data) {
            let body = data.dropFirst(2)
            let encoding: String.Encoding = byteOrder == .utf16LittleEndian ? .utf16LittleEndian : .utf16BigEndian
            if let text = String(data: body, encoding: encoding) { return (text, byteOrder) }
        }
        let hasByteOrderMark = data.starts(with: utf8ByteOrderMark)
        let body = hasByteOrderMark ? data.dropFirst(utf8ByteOrderMark.count) : data[...]
        if let text = String(data: body, encoding: .utf8) { return (text, .utf8(byteOrderMark: hasByteOrderMark)) }
        if let text = String(data: data, encoding: .windowsCP1252) { return (text, .windows1252) }
        return (String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self), .latin1)
    }

    public static func dominantLineEnding(in text: String) -> LineEnding {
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
        case .lf:
            return text
        case .crlf:
            return text.replacingOccurrences(of: "\r\n", with: "\n")
        case .cr:
            return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        }
    }
}
