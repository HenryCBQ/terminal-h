import Foundation
import Testing

@testable import DataFormats

struct XLSXEditorTests {
    private let strings = XLSXFixture.sharedStrings(["<si><t>Nombre</t></si>", "<si><t>Ana</t></si>"])

    private func book(_ rows: String, extra: [(String, String)] = []) -> Data {
        var zip = ZipFixture()
        zip.add("[Content_Types].xml", "<Types><Override PartName=\"/xl/calcChain.xml\" ContentType=\"x\"/></Types>")
        zip.add("xl/workbook.xml", XLSXFixture.workbook(sheets: ["Datos", "Otra"]))
        let relationships = XLSXFixture.relationships(targets: ["worksheets/sheet1.xml", "worksheets/sheet2.xml"])
            .replacingOccurrences(
                of: "</Relationships>",
                with: "<Relationship Id=\"rIdC\" Type=\"x/calcChain\" Target=\"calcChain.xml\"/></Relationships>")
        zip.add("xl/_rels/workbook.xml.rels", relationships)
        zip.add("xl/styles.xml", XLSXFixture.styles)
        zip.add("xl/sharedStrings.xml", strings, deflated: true)
        zip.add("xl/worksheets/sheet1.xml", XLSXFixture.sheet(rows), deflated: true)
        zip.add("xl/worksheets/sheet2.xml", XLSXFixture.sheet("<row r=\"1\"><c r=\"A1\"><v>7</v></c></row>"))
        zip.add("xl/calcChain.xml", "<calcChain/>")
        for (name, text) in extra { zip.add(name, text) }
        return zip.data()
    }

    private func part(_ name: String, of data: Data) throws -> String {
        String(decoding: try ZipArchive(data: data).data(for: name), as: UTF8.self)
    }

    @Test func savesEditedCellsAndKeepsUnchangedOnesByteForByte() throws {
        let original = book(
            "<row r=\"1\" ht=\"20\" customHeight=\"1\" spans=\"1:3\"><c r=\"A1\" t=\"s\"><v>0</v></c>"
                + "<c r=\"B1\" s=\"1\"><v>45292</v></c><c r=\"C1\"><f>SUM(1,2)</f><v>3</v></c></row>"
                + "<row r=\"2\"><c r=\"A2\" t=\"s\"><v>1</v></c><c r=\"B2\" s=\"3\"><v>5</v></c></row>")
        let before = try XLSXWorkbook(data: original)
        #expect(before.sheets[0].rows == [["Nombre", "2024-01-01", "3"], ["Ana", "5"]])
        let edited = [["Nombre", "2024-01-01", "3"], ["Ana <&> \"Luz\"", "12.5", "nuevo"], ["", "", "-3"]]
        let saved = try XLSXEditor.save([0: edited], into: original)
        let after = try XLSXWorkbook(data: saved)
        #expect(after.sheets[0].rows == edited)
        #expect(after.sheets[1].rows == [["7"]])
        let sheet = try part("xl/worksheets/sheet1.xml", of: saved)
        #expect(sheet.contains("<c r=\"B1\" s=\"1\"><v>45292</v></c>"))
        #expect(sheet.contains("<c r=\"C1\"><f>SUM(1,2)</f><v>3</v></c>"))
        #expect(sheet.contains("<row r=\"1\" ht=\"20\" customHeight=\"1\">"))
        #expect(sheet.contains("<c r=\"B2\" s=\"3\"><v>12.5</v></c>"))
        #expect(sheet.contains("<c r=\"C3\"><v>-3</v></c>"))
        #expect(sheet.contains("t=\"inlineStr\"><is><t xml:space=\"preserve\">Ana &lt;&amp;&gt; &quot;Luz&quot;</t>"))
        #expect(try part("xl/worksheets/sheet2.xml", of: saved) == (try part("xl/worksheets/sheet2.xml", of: original)))
    }

    @Test func requestsRecalculationAndDropsTheCalcChain() throws {
        let original = book("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
        let saved = try XLSXEditor.save([0: [["2"]]], into: original)
        let archive = try ZipArchive(data: saved)
        #expect(!archive.entryNames.contains("xl/calcChain.xml"))
        #expect(try part("xl/workbook.xml", of: saved).contains("<calcPr fullCalcOnLoad=\"1\"/></workbook>"))
        #expect(!(try part("[Content_Types].xml", of: saved)).contains("calcChain"))
        #expect(!(try part("xl/_rels/workbook.xml.rels", of: saved)).contains("calcChain"))
        #expect(try part("xl/_rels/workbook.xml.rels", of: saved).contains("sheet2.xml"))
    }

    @Test func unchangedWorkbookIsReturnedAsIs() throws {
        let original = book("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
        #expect(try XLSXEditor.save([0: [["1"]]], into: original) == original)
    }

    @Test func sharedFormulasLoseTheirMasterGracefully() throws {
        let original = book(
            "<row r=\"1\"><c r=\"A1\"><f t=\"shared\" ref=\"A1:A2\" si=\"0\">B1*2</f><v>2</v></c></row>"
                + "<row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"0\"/><v>4</v></c></row>")
        let saved = try XLSXEditor.save([0: [["9"], ["4"]]], into: original)
        let sheet = try part("xl/worksheets/sheet1.xml", of: saved)
        #expect(!sheet.contains("si=\"0\""))
        #expect(sheet.contains("<c r=\"A2\"><v>4</v></c>"))
        #expect(try XLSXWorkbook(data: saved).sheets[0].rows == [["9"], ["4"]])
    }

    @Test func numbersAreDetectedConservatively() {
        #expect(SheetPatcher.isPlainNumber("42"))
        #expect(SheetPatcher.isPlainNumber("-0.5"))
        #expect(SheetPatcher.isPlainNumber("0.25"))
        #expect(!SheetPatcher.isPlainNumber("007"))
        #expect(!SheetPatcher.isPlainNumber("1e5"))
        #expect(!SheetPatcher.isPlainNumber("1,5"))
        #expect(!SheetPatcher.isPlainNumber("12345678901234567890"))
        #expect(!SheetPatcher.isPlainNumber("3."))
        #expect(!SheetPatcher.isPlainNumber("inf"))
    }

    @Test func columnNames() {
        #expect(SheetPatcher.columnName(0) == "A")
        #expect(SheetPatcher.columnName(25) == "Z")
        #expect(SheetPatcher.columnName(26) == "AA")
        #expect(SheetPatcher.columnName(16383) == "XFD")
    }

    @Test func prefixedSheetsKeepTheirPrefix() throws {
        let xml = """
            <x:worksheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
            <x:dimension ref="A1"/><x:sheetData><x:row r="1"><x:c r="A1"><x:v>1</x:v></x:c></x:row></x:sheetData>\
            </x:worksheet>
            """
        let patched = try SheetPatcher.patch(xml, original: [["1"]], edited: [["1", "dos"]], part: "s")
        #expect(
            patched.contains(
                "<x:sheetData><x:row r=\"1\"><x:c r=\"A1\"><x:v>1</x:v></x:c><x:c r=\"B1\" t=\"inlineStr\">"))
        #expect(!patched.contains("dimension"))
    }

    @Test func styledBlankCellsAndRowsSurviveASave() throws {
        let original = book(
            "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"C1\" s=\"2\"/></row>"
                + "<row r=\"5\" s=\"3\"><c r=\"A5\" s=\"2\"/></row>")
        let saved = try XLSXEditor.save([0: [["9"]]], into: original)
        let sheet = try part("xl/worksheets/sheet1.xml", of: saved)
        #expect(sheet.contains("<c r=\"A1\"><v>9</v></c><c r=\"C1\" s=\"2\"/>"))
        #expect(sheet.contains("<row r=\"5\" s=\"3\"><c r=\"A5\" s=\"2\"/></row>"))
    }

    @Test func longDigitStringsAreStoredAsText() throws {
        #expect(SheetPatcher.isPlainNumber("411111111111111"))
        #expect(!SheetPatcher.isPlainNumber("41111111111111117"))
        let original = book("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
        let saved = try XLSXEditor.save([0: [["41111111111111117"]]], into: original)
        #expect(try XLSXWorkbook(data: saved).sheets[0].rows == [["41111111111111117"]])
        #expect(NumberText.format(4_111_111_111_111_111) == "4111111111111111")
    }

    @Test func anyFullCalcOnLoadValueIsTurnedOn() {
        let xml = "<workbook><calcPr calcId=\"1\" fullCalcOnLoad=\"false\"/></workbook>"
        #expect(
            WorkbookPatcher.requestFullCalculation(xml)
                == "<workbook><calcPr calcId=\"1\" fullCalcOnLoad=\"1\"/></workbook>")
    }

    @Test func impossibleRowNumbersNeverCrash() throws {
        for row in ["-9223372036854775808", "9223372036854775807", "0"] {
            let original = book("<row r=\"\(row)\"><c><v>1</v></c></row>")
            #expect(try XLSXWorkbook(data: original).sheets[0].rows == [["1"]])
            let saved = try XLSXEditor.save([0: [["2"]]], into: original)
            #expect(try XLSXWorkbook(data: saved).sheets[0].rows == [["2"]])
        }
    }
}
