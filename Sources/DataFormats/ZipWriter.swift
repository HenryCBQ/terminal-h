import Compression
import Foundation

struct ZipWriter {
    struct StoredEntry {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let uncompressedSize: Int
        let payload: Data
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
        let crc = CRC32.checksum(contents)
        if let deflated = Self.deflate(contents), deflated.count < contents.count {
            try add(
                StoredEntry(
                    name: name, method: ZipArchive.Method.deflated, flags: 0, crc: crc,
                    uncompressedSize: contents.count, payload: deflated))
        } else {
            try add(
                StoredEntry(
                    name: name, method: ZipArchive.Method.stored, flags: 0, crc: crc, uncompressedSize: contents.count,
                    payload: contents))
        }
    }

    func finish() throws -> Data {
        guard output.count + central.count < Layout.maximumSize else { throw ZipError.tooLarge }
        var tail = Self.le32(ZipArchive.Signature.endOfCentralDirectory) + Self.le16(0) + Self.le16(0)
        tail += Self.le16(UInt16(count)) + Self.le16(UInt16(count))
        tail += Self.le32(UInt32(central.count)) + Self.le32(UInt32(output.count)) + Self.le16(0)
        var result = Data(capacity: output.count + central.count + tail.count)
        result.append(contentsOf: output)
        result.append(contentsOf: central)
        result.append(contentsOf: tail)
        return result
    }

    private static func deflate(_ contents: Data) -> Data? {
        guard !contents.isEmpty else { return nil }
        let capacity = contents.count + contents.count / 16 + 64
        var destination = Data(count: capacity)
        let written = contents.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
            destination.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) -> Int in
                guard let sourceBase = source.bindMemory(to: UInt8.self).baseAddress,
                    let targetBase = target.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_encode_buffer(
                    targetBase, target.count, sourceBase, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        destination.removeSubrange(written..<capacity)
        return destination
    }

    private static func le16(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8(value >> 8)]
    }

    private static func le32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
    }
}
