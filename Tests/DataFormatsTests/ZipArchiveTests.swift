import Foundation
import Testing

@testable import DataFormats

struct ZipArchiveTests {
    @Test func readsStoredAndDeflatedEntries() throws {
        var fixture = ZipFixture()
        fixture.add("hola.txt", "hola mundo")
        fixture.add("carpeta/largo.txt", String(repeating: "año tras año ", count: 500), deflated: true)
        let archive = try ZipArchive(data: fixture.data())
        #expect(archive.entryNames == ["hola.txt", "carpeta/largo.txt"])
        #expect(try archive.data(for: "hola.txt") == Data("hola mundo".utf8))
        let long = try archive.data(for: "carpeta/largo.txt")
        #expect(String(decoding: long, as: UTF8.self) == String(repeating: "año tras año ", count: 500))
    }

    @Test func deflatedPayloadIsActuallyCompressed() {
        let original = Array(String(repeating: "abc", count: 1000).utf8)
        #expect(ZipFixture.deflate(original).count < original.count / 10)
    }

    @Test func emptyEntriesDecode() throws {
        var fixture = ZipFixture()
        fixture.add("vacio", "")
        #expect(try ZipArchive(data: fixture.data()).data(for: "vacio").isEmpty)
    }

    @Test func findsTheEndRecordBehindAComment() throws {
        var fixture = ZipFixture()
        fixture.add("a.txt", "a")
        fixture.comment = Array("comentario con PK\u{05}\u{06} dentro".utf8)
        let archive = try ZipArchive(data: fixture.data())
        #expect(try archive.data(for: "a.txt") == Data("a".utf8))
    }

    @Test func missingEntryThrows() throws {
        var fixture = ZipFixture()
        fixture.add("a.txt", "a")
        let archive = try ZipArchive(data: fixture.data())
        #expect(throws: ZipError.missing("b.txt")) { try archive.data(for: "b.txt") }
    }

    @Test func checksumMismatchThrows() throws {
        var fixture = ZipFixture()
        fixture.entries.append(.init(name: "a.txt", contents: Array("a".utf8), deflated: true, crcOverride: 1))
        let archive = try ZipArchive(data: fixture.data())
        #expect(throws: ZipError.checksumMismatch("a.txt")) { try archive.data(for: "a.txt") }
    }

    @Test func encryptedEntriesAreRejected() throws {
        var fixture = ZipFixture()
        fixture.entries.append(.init(name: "a.txt", contents: Array("a".utf8), deflated: false, flags: 1))
        let archive = try ZipArchive(data: fixture.data())
        #expect(throws: ZipError.encrypted) { try archive.data(for: "a.txt") }
    }

    @Test func zip64IsRejected() {
        var fixture = ZipFixture()
        fixture.add("a.txt", "a")
        var bytes = [UInt8](fixture.data())
        let endRecord = bytes.count - 22
        bytes.replaceSubrange((endRecord + 16)..<(endRecord + 20), with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: ZipError.zip64) { try ZipArchive(data: Data(bytes)) }
    }

    @Test func garbageIsNotAnArchive() {
        #expect(throws: ZipError.notAnArchive) { try ZipArchive(data: Data("no soy un zip".utf8)) }
        #expect(throws: ZipError.notAnArchive) { try ZipArchive(data: Data()) }
    }

    @Test func truncatedArchiveIsRejected() {
        var fixture = ZipFixture()
        fixture.add("a.txt", String(repeating: "x", count: 200))
        let bytes = [UInt8](fixture.data())
        #expect(throws: ZipError.self) { try ZipArchive(data: Data(bytes.prefix(bytes.count - 5))) }
        #expect(throws: ZipError.self) { try ZipArchive(data: Data(bytes.suffix(60))) }
    }

    @Test func corruptDeflateStreamThrows() throws {
        var fixture = ZipFixture()
        fixture.add("a.txt", String(repeating: "hola ", count: 100), deflated: true)
        var bytes = [UInt8](fixture.data())
        for index in 37..<41 { bytes[index] ^= 0xFF }
        let archive = try ZipArchive(data: Data(bytes))
        #expect(throws: ZipError.self) { try archive.data(for: "a.txt") }
    }

    @Test func crc32MatchesKnownValues() {
        #expect(CRC32.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.checksum([UInt8]()) == 0)
    }
}
