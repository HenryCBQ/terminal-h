import Foundation
import Testing

@testable import DataFormats

struct XLSXPartsTests {
    @Test func recognizesDateFormatCodes() {
        #expect(XLSXDateFormat.kind(ofCode: "dd/mm/yyyy") == .date)
        #expect(XLSXDateFormat.kind(ofCode: "[$-409]h:mm AM/PM") == .time)
        #expect(XLSXDateFormat.kind(ofCode: "[h]:mm:ss") == .elapsed)
        #expect(XLSXDateFormat.kind(ofCode: "mmmm") == .date)
        #expect(XLSXDateFormat.kind(ofCode: "#,##0.00 \"días\"") == nil)
        #expect(XLSXDateFormat.kind(ofCode: "[Red]0.00") == nil)
        #expect(XLSXDateFormat.kind(ofCode: "General") == nil)
        #expect(XLSXDateFormat.kind(ofCode: "0\\d") == nil)
    }

    @Test func builtinFormatsAreDatesOnlyWithoutACustomCode() {
        #expect(XLSXDateFormat.kind(formatID: 14, customCode: nil) == .date)
        #expect(XLSXDateFormat.kind(formatID: 47, customCode: nil) == .time)
        #expect(XLSXDateFormat.kind(formatID: 2, customCode: nil) == nil)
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

    @Test func timesAndElapsedHoursDoNotShowADate() {
        #expect(XLSXDateFormat.format(serial: 45292.75, date1904: false, kind: .time) == "18:00")
        #expect(XLSXDateFormat.format(serial: 1.5, date1904: false, kind: .elapsed) == "36:00")
        #expect(XLSXDateFormat.format(serial: 0, date1904: false, kind: .elapsed) == "0:00")
    }

    @Test func literalEscapeSequencesSurviveARoundTrip() {
        let text = "uno_x0041_dos _x_ \u{1}"
        #expect(OOXMLText.unescape(SheetPatcher.escape(text).replacingOccurrences(of: "&amp;", with: "&")) == text)
    }
}
