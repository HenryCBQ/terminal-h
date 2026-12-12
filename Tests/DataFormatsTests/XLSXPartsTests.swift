import Foundation
import Testing

@testable import DataFormats

struct XLSXPartsTests {
    @Test func recognizesDateFormatCodes() {
        #expect(XLSXDateFormat.isDateCode("dd/mm/yyyy"))
        #expect(XLSXDateFormat.isDateCode("[$-409]h:mm AM/PM"))
        #expect(!XLSXDateFormat.isDateCode("#,##0.00 \"días\""))
        #expect(!XLSXDateFormat.isDateCode("[Red]0.00"))
        #expect(!XLSXDateFormat.isDateCode("General"))
        #expect(!XLSXDateFormat.isDateCode("0\\d"))
    }

    @Test func builtinFormatsAreDatesOnlyWithoutACustomCode() {
        #expect(XLSXDateFormat.isDate(formatID: 14, customCode: nil))
        #expect(XLSXDateFormat.isDate(formatID: 47, customCode: nil))
        #expect(!XLSXDateFormat.isDate(formatID: 2, customCode: nil))
    }

    @Test func formatsTimeOnlySerials() {
        #expect(XLSXDateFormat.format(serial: 0.5, date1904: false) == "12:00")
        #expect(XLSXDateFormat.format(serial: 45292.9999999, date1904: false) == "2024-01-02")
    }

    @Test func resolvesRelationshipTargets() {
        #expect(RelationshipsReader.resolve("worksheets/sheet1.xml", relativeTo: "xl") == "xl/worksheets/sheet1.xml")
        #expect(RelationshipsReader.resolve("/xl/worksheets/a.xml", relativeTo: "xl") == "xl/worksheets/a.xml")
        #expect(RelationshipsReader.resolve("../xl/./b.xml", relativeTo: "xl") == "xl/b.xml")
    }

    @Test func parsesColumnReferences() {
        #expect(CellReference.columnIndex("A1") == 0)
        #expect(CellReference.columnIndex("Z9") == 25)
        #expect(CellReference.columnIndex("AA10") == 26)
        #expect(CellReference.columnIndex("$B$3") == 1)
        #expect(CellReference.columnIndex("12") == nil)
    }

    @Test func unescapesOOXMLCharacters() {
        #expect(OOXMLText.unescape("a_x000D_b") == "a\rb")
        #expect(OOXMLText.unescape("_x_y") == "_x_y")
    }
}
