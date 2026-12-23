import Foundation
import TerminalCore
import Testing

@testable import TerminalViewers

struct TableSourceTests {
    @Test func csvSavesWithItsDelimiterLineEndingAndByteOrderMark() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("nombre;edad\r\nAna;34\r\n\"Luis; hijo\";9\r\n".utf8)
        let file = try directory.file("personas.csv", data: original)
        let source = try TableSource.csv(
            url: file, delimiter: nil, plan: FileLoadPlan(readLength: nil, isTruncated: false))
        #expect(source.kindName == "CSV")
        #expect(source.delimiter == ";")
        #expect(source.lineEnding == .crlf)
        #expect(source.isEditable)
        let rows = try #require(source.sheets.first?.rows)
        #expect(rows == [["nombre", "edad"], ["Ana", "34"], ["Luis; hijo", "9"]])
        #expect(try source.serialized(rows: rows) == original)
    }

    @Test func tsvFilesAreNamedTSV() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("datos.tsv", text: "a\tb\n1\t2\n")
        let source = try TableSource.csv(
            url: file, delimiter: "\t", plan: FileLoadPlan(readLength: nil, isTruncated: false))
        #expect(source.kindName == "TSV")
        #expect(source.sheets.first?.rows == [["a", "b"], ["1", "2"]])
    }

    @Test func truncatedCSVIsReadOnly() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("datos.csv", text: "a,b\n1,2\n3,")
        let source = try TableSource.csv(
            url: file, delimiter: nil, plan: FileLoadPlan(readLength: 9, isTruncated: true))
        #expect(!source.isEditable)
        #expect(source.sheets.first?.rows == [["a", "b"], ["1", "2"]])
    }

    @Test func windows1252TablesRefuseCharactersTheyCannotHold() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("precios.csv", data: Data([0x61, 0x3B, 0x80, 0x0A]))
        var source = try TableSource.csv(
            url: file, delimiter: nil, plan: FileLoadPlan(readLength: nil, isTruncated: false))
        #expect(source.encoding == .windows1252)
        #expect(source.sheets.first?.rows == [["a", "€"]])
        #expect(try source.serialized(rows: [["a", "€"]]) == Data([0x61, 0x3B, 0x80, 0x0A]))
        #expect(throws: UnrepresentableTextError.self) { try source.serialized(rows: [["a", "😀"]]) }
        source.encoding = .utf8(byteOrderMark: false)
        #expect(try source.serialized(rows: [["a", "😀"]]) == Data("a;😀\n".utf8))
    }

    @Test func csvKeepsEveryKindOfLineEnding() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        for text in ["a,b\rc,d\r", "a,\"x\r\ny\r\nz\"\nc,d\n"] {
            let file = try directory.file("datos.csv", text: text)
            let source = try TableSource.csv(
                url: file, delimiter: nil, plan: FileLoadPlan(readLength: nil, isTruncated: false))
            let rows = try #require(source.sheets.first?.rows)
            #expect(try source.serialized(rows: rows) == Data(text.utf8))
        }
    }
}
