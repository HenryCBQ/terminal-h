import Compression
import Foundation

@testable import DataFormats

struct ZipFixture {
    struct Entry {
        let name: String
        let contents: [UInt8]
        let deflated: Bool
        var flags: UInt16 = 0
        var crcOverride: UInt32?
        var sizeOverride: UInt32?
    }

    var entries: [Entry] = []
    var comment: [UInt8] = []

    mutating func add(_ name: String, _ text: String, deflated: Bool = false) {
        entries.append(Entry(name: name, contents: Array(text.utf8), deflated: deflated))
    }

    func data() -> Data {
        var output: [UInt8] = []
        var central: [UInt8] = []
        for entry in entries {
            let payload = entry.deflated ? Self.deflate(entry.contents) : entry.contents
            let crc = entry.crcOverride ?? CRC32.checksum(entry.contents)
            let name = Array(entry.name.utf8)
            let offset = UInt32(output.count)
            let method: UInt16 = entry.deflated ? 8 : 0
            output += Self.le32(0x0403_4B50) + Self.le16(20) + Self.le16(entry.flags) + Self.le16(method)
            output += Self.le16(0) + Self.le16(0) + Self.le32(crc)
            output += Self.le32(UInt32(payload.count)) + Self.le32(entry.sizeOverride ?? UInt32(entry.contents.count))
            output += Self.le16(UInt16(name.count)) + Self.le16(0) + name + payload
            central += Self.le32(0x0201_4B50) + Self.le16(20) + Self.le16(20) + Self.le16(entry.flags)
            central += Self.le16(method) + Self.le16(0) + Self.le16(0) + Self.le32(crc)
            central += Self.le32(UInt32(payload.count)) + Self.le32(entry.sizeOverride ?? UInt32(entry.contents.count))
            central += Self.le16(UInt16(name.count)) + Self.le16(0) + Self.le16(0) + Self.le16(0) + Self.le16(0)
            central += Self.le32(0) + Self.le32(offset) + name
        }
        let directoryOffset = UInt32(output.count)
        output += central
        output += Self.le32(0x0605_4B50) + Self.le16(0) + Self.le16(0)
        output += Self.le16(UInt16(entries.count)) + Self.le16(UInt16(entries.count))
        output += Self.le32(UInt32(central.count)) + Self.le32(directoryOffset)
        output += Self.le16(UInt16(comment.count)) + comment
        return Data(output)
    }

    static func deflate(_ bytes: [UInt8]) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: bytes.count + 1024)
        let written = bytes.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                compression_encode_buffer(
                    destination.baseAddress!, destination.count, source.baseAddress!, source.count, nil,
                    COMPRESSION_ZLIB)
            }
        }
        return Array(output.prefix(written))
    }

    static func le16(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8(value >> 8)]
    }

    static func le32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
    }
}
