import Compression
import Foundation

public struct ZipError: Error, Equatable, Sendable {
    public let message: String

    init(_ message: String) {
        self.message = message
    }

    static let notAnArchive = ZipError("El archivo no es un ZIP válido.")
    static let zip64 = ZipError("Los archivos ZIP64 no están soportados.")
    static let encrypted = ZipError("El archivo ZIP está cifrado y no se puede abrir.")
    static let tooLarge = ZipError("El contenido del ZIP es demasiado grande para abrirlo.")

    static func corrupt(_ name: String) -> ZipError {
        ZipError("La entrada «\(name)» del ZIP está dañada.")
    }

    static func missing(_ name: String) -> ZipError {
        ZipError("No se encontró «\(name)» dentro del ZIP.")
    }

    static func unsupportedMethod(_ method: UInt16, _ name: String) -> ZipError {
        ZipError("La entrada «\(name)» usa un método de compresión no soportado (\(method)).")
    }

    static func checksumMismatch(_ name: String) -> ZipError {
        ZipError("La suma de verificación de «\(name)» no coincide; el ZIP está dañado.")
    }
}

public struct ZipArchive: Sendable {
    struct Entry: Sendable {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    enum Signature {
        static let endOfCentralDirectory: UInt32 = 0x0605_4B50
        static let zip64Locator: UInt32 = 0x0706_4B50
        static let centralDirectory: UInt32 = 0x0201_4B50
        static let localHeader: UInt32 = 0x0403_4B50
    }

    enum Method {
        static let stored: UInt16 = 0
        static let deflated: UInt16 = 8
    }

    enum Layout {
        static let endRecordSize = 22
        static let zip64LocatorSize = 20
        static let maximumCommentLength = 0xFFFF
        static let centralHeaderSize = 46
        static let localHeaderSize = 30
        static let encryptedFlag: UInt16 = 1
        static let utf8NameFlag: UInt16 = 1 << 11
        static let maximumEntrySize = 1 << 30
    }

    private let bytes: [UInt8]
    private let entries: [String: Entry]
    public let entryNames: [String]

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        let endRecord = try Self.findEndRecord(in: bytes)
        let parsed = try Self.readCentralDirectory(in: bytes, endRecord: endRecord)
        self.bytes = bytes
        self.entryNames = parsed.map(\.name)
        self.entries = Dictionary(parsed.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func data(for name: String) throws -> Data {
        guard let entry = entries[name] else { throw ZipError.missing(name) }
        guard entry.flags & Layout.encryptedFlag == 0 else { throw ZipError.encrypted }
        let start = try payloadStart(of: entry)
        guard start + entry.compressedSize <= bytes.count else { throw ZipError.corrupt(name) }
        let payload = bytes[start..<(start + entry.compressedSize)]
        let contents: [UInt8]
        switch entry.method {
        case Method.stored:
            guard entry.compressedSize == entry.uncompressedSize else { throw ZipError.corrupt(name) }
            contents = Array(payload)
        case Method.deflated:
            contents = try Self.inflate(payload, expectedSize: entry.uncompressedSize, name: name)
        default:
            throw ZipError.unsupportedMethod(entry.method, name)
        }
        guard CRC32.checksum(contents) == entry.crc else { throw ZipError.checksumMismatch(name) }
        return Data(contents)
    }

    func storedEntry(_ name: String) throws -> ZipWriter.StoredEntry {
        guard let entry = entries[name] else { throw ZipError.missing(name) }
        let start = try payloadStart(of: entry)
        guard start + entry.compressedSize <= bytes.count else { throw ZipError.corrupt(name) }
        return ZipWriter.StoredEntry(
            name: name, method: entry.method, flags: entry.flags, crc: entry.crc,
            uncompressedSize: entry.uncompressedSize, payload: bytes[start..<(start + entry.compressedSize)])
    }

    private func payloadStart(of entry: Entry) throws -> Int {
        let offset = entry.localHeaderOffset
        guard offset + Layout.localHeaderSize <= bytes.count,
            Self.uint32(bytes, offset) == Signature.localHeader
        else { throw ZipError.corrupt(entry.name) }
        let nameLength = Int(Self.uint16(bytes, offset + 26))
        let extraLength = Int(Self.uint16(bytes, offset + 28))
        return offset + Layout.localHeaderSize + nameLength + extraLength
    }

    private static func findEndRecord(in bytes: [UInt8]) throws -> Int {
        guard bytes.count >= Layout.endRecordSize else { throw ZipError.notAnArchive }
        let last = bytes.count - Layout.endRecordSize
        let first = max(0, last - Layout.maximumCommentLength)
        for offset in stride(from: last, through: first, by: -1)
        where uint32(bytes, offset) == Signature.endOfCentralDirectory {
            let commentLength = Int(uint16(bytes, offset + 20))
            if offset + Layout.endRecordSize + commentLength <= bytes.count {
                return offset
            }
        }
        throw ZipError.notAnArchive
    }

    private static func readCentralDirectory(in bytes: [UInt8], endRecord: Int) throws -> [Entry] {
        let locator = endRecord - Layout.zip64LocatorSize
        if locator >= 0 && uint32(bytes, locator) == Signature.zip64Locator {
            throw ZipError.zip64
        }
        let entryCount = Int(uint16(bytes, endRecord + 10))
        let directorySize = Int(uint32(bytes, endRecord + 12))
        let directoryOffset = Int(uint32(bytes, endRecord + 16))
        if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            throw ZipError.zip64
        }
        guard directoryOffset + directorySize <= endRecord else { throw ZipError.notAnArchive }
        var entries: [Entry] = []
        entries.reserveCapacity(entryCount)
        var offset = directoryOffset
        for _ in 0..<entryCount {
            let entry = try readCentralEntry(in: bytes, at: offset)
            entries.append(entry.entry)
            offset = entry.next
        }
        return entries
    }

    private static func readCentralEntry(in bytes: [UInt8], at offset: Int) throws -> (entry: Entry, next: Int) {
        guard offset + Layout.centralHeaderSize <= bytes.count,
            uint32(bytes, offset) == Signature.centralDirectory
        else { throw ZipError.notAnArchive }
        let flags = uint16(bytes, offset + 8)
        let method = uint16(bytes, offset + 10)
        let crc = uint32(bytes, offset + 16)
        let compressedSize = uint32(bytes, offset + 20)
        let uncompressedSize = uint32(bytes, offset + 24)
        let nameLength = Int(uint16(bytes, offset + 28))
        let extraLength = Int(uint16(bytes, offset + 30))
        let commentLength = Int(uint16(bytes, offset + 32))
        let localHeaderOffset = uint32(bytes, offset + 42)
        if compressedSize == 0xFFFF_FFFF || uncompressedSize == 0xFFFF_FFFF || localHeaderOffset == 0xFFFF_FFFF {
            throw ZipError.zip64
        }
        let nameStart = offset + Layout.centralHeaderSize
        let next = nameStart + nameLength + extraLength + commentLength
        guard next <= bytes.count else { throw ZipError.notAnArchive }
        let nameBytes = bytes[nameStart..<(nameStart + nameLength)]
        let entry = Entry(
            name: decodeName(nameBytes, utf8: flags & Layout.utf8NameFlag != 0),
            method: method,
            flags: flags,
            crc: crc,
            compressedSize: Int(compressedSize),
            uncompressedSize: Int(uncompressedSize),
            localHeaderOffset: Int(localHeaderOffset))
        return (entry, next)
    }

    private static func decodeName(_ bytes: ArraySlice<UInt8>, utf8: Bool) -> String {
        if let name = String(bytes: bytes, encoding: .utf8) {
            return name
        }
        return String(bytes: bytes, encoding: utf8 ? .utf8 : .isoLatin1) ?? String(decoding: bytes, as: UTF8.self)
    }

    private static func inflate(_ payload: ArraySlice<UInt8>, expectedSize: Int, name: String) throws -> [UInt8] {
        guard expectedSize <= Layout.maximumEntrySize else { throw ZipError.tooLarge }
        guard expectedSize > 0 else { return [] }
        guard !payload.isEmpty else { throw ZipError.corrupt(name) }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let written = payload.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                guard let sourceBase = source.baseAddress, let destinationBase = destination.baseAddress else {
                    return 0
                }
                return compression_decode_buffer(
                    destinationBase, expectedSize, sourceBase, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { throw ZipError.corrupt(name) }
        return output
    }

    static func uint16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    static func uint32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }
}
