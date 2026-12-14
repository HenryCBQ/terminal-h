import Compression
import Foundation

struct ZipWriter {
    struct StoredEntry {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let uncompressedSize: Int
        let payload: ArraySlice<UInt8>
    }

    private enum Layout {
        static let version: UInt16 = 20
        static let dataDescriptorFlag: UInt16 = 1 << 3
        static let utf8NameFlag: UInt16 = 1 << 11
        static let maximumSize = Int(UInt32.max) - 1
        static let maximumEntries = Int(UInt16.max) - 1
    }

    private var output: [UInt8] = []
    private var central: [UInt8] = []
    private var count = 0

    mutating func add(_ entry: StoredEntry) throws {
        let name = Array(entry.name.utf8)
        guard output.count + entry.payload.count < Layout.maximumSize, count < Layout.maximumEntries,
            name.count <= Int(UInt16.max)
        else { throw ZipError.tooLarge }
        let flags = (entry.flags & ~Layout.dataDescriptorFlag) | Layout.utf8NameFlag
        let offset = UInt32(output.count)
        var header: [UInt8] = []
        header += Self.le32(ZipArchive.Signature.localHeader) + Self.le16(Layout.version) + Self.le16(flags)
        header += Self.le16(entry.method) + Self.le16(0) + Self.le16(0x21) + Self.le32(entry.crc)
        header += Self.le32(UInt32(entry.payload.count)) + Self.le32(UInt32(entry.uncompressedSize))
        header += Self.le16(UInt16(name.count)) + Self.le16(0)
        output += header
        output += name
        output += entry.payload
        central += Self.le32(ZipArchive.Signature.centralDirectory) + Self.le16(Layout.version)
        central += Self.le16(Layout.version) + Self.le16(flags) + Self.le16(entry.method) + Self.le16(0)
        central += Self.le16(0x21) + Self.le32(entry.crc) + Self.le32(UInt32(entry.payload.count))
        central += Self.le32(UInt32(entry.uncompressedSize)) + Self.le16(UInt16(name.count))
        central += Self.le16(0) + Self.le16(0) + Self.le16(0) + Self.le16(0) + Self.le32(0) + Self.le32(offset)
        central += name
        count += 1
    }

    mutating func add(_ name: String, contents: Data) throws {
        let bytes = [UInt8](contents)
        let crc = CRC32.checksum(bytes)
        if let deflated = Self.deflate(bytes), deflated.count < bytes.count {
            try add(
                StoredEntry(
                    name: name, method: ZipArchive.Method.deflated, flags: 0, crc: crc, uncompressedSize: bytes.count,
                    payload: deflated[...]))
        } else {
            try add(
                StoredEntry(
                    name: name, method: ZipArchive.Method.stored, flags: 0, crc: crc, uncompressedSize: bytes.count,
                    payload: bytes[...]))
        }
    }

    func finish() throws -> Data {
        guard output.count + central.count < Layout.maximumSize else { throw ZipError.tooLarge }
        var result = output
        let directoryOffset = UInt32(result.count)
        result += central
        result += Self.le32(ZipArchive.Signature.endOfCentralDirectory) + Self.le16(0) + Self.le16(0)
        result += Self.le16(UInt16(count)) + Self.le16(UInt16(count))
        result += Self.le32(UInt32(central.count)) + Self.le32(directoryOffset) + Self.le16(0)
        return Data(result)
    }

    private static func deflate(_ bytes: [UInt8]) -> [UInt8]? {
        guard !bytes.isEmpty else { return nil }
        var destination = [UInt8](repeating: 0, count: bytes.count + bytes.count / 16 + 64)
        let written = bytes.withUnsafeBufferPointer { source in
            destination.withUnsafeMutableBufferPointer { target in
                guard let sourceBase = source.baseAddress, let targetBase = target.baseAddress else { return 0 }
                return compression_encode_buffer(
                    targetBase, target.count, sourceBase, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Array(destination.prefix(written))
    }

    private static func le16(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8(value >> 8)]
    }

    private static func le32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
    }
}
