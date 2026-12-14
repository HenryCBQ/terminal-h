import Foundation
import Testing

@testable import DataFormats

struct XLSXWorkbookTests {
    private let strings = XLSXFixture.sharedStrings([
        "<si><t>Nombre</t></si>",
        "<si><r><t>Rico </t></r><r><rPr><b/></rPr><t xml:space=\"preserve\">texto</t></r></si>",
        "<si><t>árbol &amp; ñandú</t><rPh><t>ignorar</t></rPh></si>",
    ])

    private func workbook(_ rows: String, sharedStrings: String? = nil, date1904: Bool = false) throws -> XLSXSheet {
        let data = XLSXFixture.archive(
            sheets: [("Hoja1", XLSXFixture.sheet(rows))], sharedStrings: sharedStrings ?? strings, date1904: date1904)
        return try #require(try XLSXWorkbook(data: data).sheets.first)
    }

    @Test func readsSharedAndRichStrings() throws {
        let sheet = try workbook(
            "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" t=\"s\"><v>1</v></c>"
                + "<c r=\"C1\" t=\"s\"><v>2</v></c></row>")
        #expect(sheet.name == "Hoja1")
        #expect(sheet.rows == [["Nombre", "Rico texto", "árbol & ñandú"]])
        #expect(sheet.columnCount == 3)
    }

    @Test func readsInlineStringsBooleansErrorsAndFormulas() throws {
        let sheet = try workbook(
            "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>en línea</t></is></c>"
                + "<c r=\"B1\" t=\"b\"><v>1</v></c><c r=\"C1\" t=\"b\"><v>0</v></c>"
                + "<c r=\"D1\" t=\"e\"><v>#DIV/0!</v></c>"
                + "<c r=\"E1\"><f>SUM(1,2)</f><v>3</v></c>"
                + "<c r=\"F1\" t=\"str\"><f>CONCAT(\"a\",\"b\")</f><v>ab</v></c></row>")
        #expect(sheet.rows == [["en línea", "VERDADERO", "FALSO", "#DIV/0!", "3", "ab"]])
    }

    @Test func formatsNumbers() throws {
        let sheet = try workbook(
            "<row r=\"1\"><c r=\"A1\"><v>42</v></c><c r=\"B1\"><v>3.5</v></c><c r=\"C1\"><v>-0.1</v></c>"
                + "<c r=\"D1\"><v>1.0E+2</v></c><c r=\"E1\"><v>0.30000000000000004</v></c>"
                + "<c r=\"F1\" s=\"3\"><v>12.25</v></c></row>")
        #expect(sheet.rows == [["42", "3.5", "-0.1", "100", "0.30000000000000004", "12.25"]])
    }

    @Test func convertsDateSerials() throws {
        let sheet = try workbook(
            "<row r=\"1\"><c r=\"A1\" s=\"1\"><v>45292</v></c><c r=\"B1\" s=\"2\"><v>45292.75</v></c>"
                + "<c r=\"C1\" s=\"1\"><v>60</v></c><c r=\"D1\" s=\"1\"><v>59</v></c>"
                + "<c r=\"E1\" s=\"1\"><v>61</v></c><c r=\"F1\" s=\"1\"><v>1</v></c></row>")
        let expected = ["2024-01-01", "2024-01-01 18:00", "1900-02-29", "1900-02-28", "1900-03-01", "1900-01-01"]
        #expect(sheet.rows == [expected])
    }

    @Test func honorsTheDate1904System() throws {
        let sheet = try workbook(
            "<row r=\"1\"><c r=\"A1\" s=\"1\"><v>0</v></c><c r=\"B1\" s=\"1\"><v>43830</v></c></row>",
            date1904: true)
        #expect(sheet.rows == [["1904-01-01", "2024-01-01"]])
    }

    @Test func fillsGapsInReferences() throws {
        let sheet = try workbook(
            "<row r=\"2\"><c r=\"C2\"><v>1</v></c></row>"
                + "<row r=\"4\"><c r=\"A4\"><v>2</v></c><c r=\"AA4\"><v>3</v></c></row>"
                + "<row r=\"5\"><c r=\"B5\" s=\"1\"/></row><row r=\"9\"/>")
        let expectedFourth = ["2"] + Array(repeating: "", count: 25) + ["3"]
        #expect(sheet.rows == [[], ["", "", "1"], [], expectedFourth])
        #expect(sheet.columnCount == 27)
    }

    @Test func cellsWithoutReferencesFollowEachOther() throws {
        let sheet = try workbook("<row><c><v>1</v></c><c><v>2</v></c></row><row><c><v>3</v></c></row>")
        #expect(sheet.rows == [["1", "2"], ["3"]])
    }

    @Test func readsTwoSheetsInWorkbookOrder() throws {
        let data = XLSXFixture.archive(
            sheets: [
                ("Ventas", XLSXFixture.sheet("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")),
                ("Vacía", XLSXFixture.sheet("")),
            ],
            sharedStrings: nil, absoluteTargets: true)
        let workbook = try XLSXWorkbook(data: data)
        #expect(workbook.sheets.map(\.name) == ["Ventas", "Vacía"])
        #expect(workbook.sheets[0].rows == [["1"]])
        #expect(workbook.sheets[1].rows.isEmpty)
        #expect(workbook.sheets[1].columnCount == 0)
    }

    @Test func missingSharedStringsLeavesStringCellsEmpty() throws {
        let data = XLSXFixture.archive(
            sheets: [
                (
                    "Hoja1",
                    XLSXFixture.sheet("<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\"><v>7</v></c></row>")
                )
            ],
            sharedStrings: nil)
        #expect(try XLSXWorkbook(data: data).sheets[0].rows == [["", "7"]])
    }

    @Test func readsFromAURL() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: url) }
        try XLSXFixture.archive(sheets: [("Hoja1", XLSXFixture.sheet(""))], sharedStrings: nil).write(to: url)
        #expect(try XLSXWorkbook(url: url).sheets.map(\.name) == ["Hoja1"])
    }

    @Test func corruptArchiveThrows() {
        #expect(throws: XLSXError.self) { try XLSXWorkbook(data: Data("PK no es un libro".utf8)) }
        #expect(throws: XLSXError.legacyOrProtected) {
            try XLSXWorkbook(data: Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]))
        }
    }

    @Test func archiveWithoutWorkbookThrows() {
        var zip = ZipFixture()
        zip.add("hola.txt", "hola")
        #expect(throws: XLSXError.notAWorkbook) { try XLSXWorkbook(data: zip.data()) }
    }

    @Test func malformedSheetXMLThrows() {
        let data = XLSXFixture.archive(sheets: [("Hoja1", "<worksheet><sheetData><row>")], sharedStrings: nil)
        #expect(throws: XLSXError.malformedPart("xl/worksheets/sheet1.xml")) { try XLSXWorkbook(data: data) }
    }

    @Test func missingFileThrows() {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).xlsx")
        #expect(throws: XLSXError.unreadable) { try XLSXWorkbook(url: url) }
    }

    @Test func refusesSheetsWithTooManyCells() throws {
        let rows = (1...260).map { "<row r=\"\($0)\"><c r=\"XFD\($0)\"><v>1</v></c></row>" }.joined()
        #expect(throws: XLSXError.tooLarge) { try workbook(rows) }
    }
}
