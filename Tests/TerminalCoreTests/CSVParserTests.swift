import Foundation
import Testing

@testable import TerminalCore

struct CSVParserTests {
    @Test func parsesSimpleRows() {
        let document = CSVParser.parse("a,b,c\n1,2,3\n")
        #expect(document.rows == [["a", "b", "c"], ["1", "2", "3"]])
        #expect(document.delimiter == ",")
        #expect(document.lineEnding == .lf)
        #expect(document.columnCount == 3)
    }

    @Test func trailingNewlineDoesNotAddARow() {
        #expect(CSVParser.parse("a\nb\n").rows == [["a"], ["b"]])
        #expect(CSVParser.parse("a\nb").rows == [["a"], ["b"]])
        #expect(CSVParser.parse("a\r\nb\r\n").rows == [["a"], ["b"]])
    }

    @Test func emptyInputHasNoRows() {
        let document = CSVParser.parse("")
        #expect(document.rows.isEmpty)
        #expect(document.columnCount == 0)
    }

    @Test func blankLinesInsideAreKept() {
        #expect(CSVParser.parse("a\n\nb\n").rows == [["a"], [""], ["b"]])
    }

    @Test func emptyFieldsAreKept() {
        #expect(CSVParser.parse(",a,,\n").rows == [["", "a", "", ""]])
        #expect(CSVParser.parse("a,").rows == [["a", ""]])
    }

    @Test func quotedFieldsHandleDoubledQuotesDelimitersAndNewlines() {
        let text = "\"hola, mundo\",\"dice \"\"sí\"\"\",\"línea 1\nlínea 2\"\nx,\"\",y\n"
        #expect(
            CSVParser.parse(text).rows == [["hola, mundo", "dice \"sí\"", "línea 1\nlínea 2"], ["x", "", "y"]])
    }

    @Test func quotedFieldKeepsCRLFInside() {
        #expect(CSVParser.parse("\"a\r\nb\",c\r\n").rows == [["a\r\nb", "c"]])
    }

    @Test func textAfterAClosingQuoteIsKept() {
        #expect(CSVParser.parse("\"ab\"cd,e\n").rows == [["abcd", "e"]])
    }

    @Test func unterminatedQuoteRunsToTheEnd() {
        #expect(CSVParser.parse("a,\"bc\nd").rows == [["a", "bc\nd"]])
    }

    @Test func raggedRowsAreKeptAsIs() {
        let document = CSVParser.parse("a,b,c\n1\n1,2,3,4\n")
        #expect(document.rows == [["a", "b", "c"], ["1"], ["1", "2", "3", "4"]])
        #expect(document.columnCount == 4)
    }

    @Test func detectsLineEndings() {
        #expect(CSVParser.parse("a,b\r\nc,d\r\n").lineEnding == .crlf)
        #expect(CSVParser.parse("\"x\r\ny\",b\nc,d\n").lineEnding == .lf)
        #expect(CSVParser.parse("a,b").lineEnding == .lf)
    }

    @Test func loneCarriageReturnEndsARow() {
        #expect(CSVParser.parse("a,b\rc,d\r").rows == [["a", "b"], ["c", "d"]])
    }

    @Test func stripsTheByteOrderMark() {
        let data = Data([0xEF, 0xBB, 0xBF] + Array("nombre;edad\nAna;30\n".utf8))
        let document = CSVParser.parse(data: data)
        #expect(document.rows == [["nombre", "edad"], ["Ana", "30"]])
        #expect(document.delimiter == ";")
        #expect(CSVParser.parse("\u{FEFF}a,b\n").rows == [["a", "b"]])
    }

    @Test func detectsDelimiters() {
        #expect(CSVParser.detectDelimiter(in: "a,b,c\n1,2,3\n") == ",")
        #expect(CSVParser.detectDelimiter(in: "a;b;c\n1,5;2,5;3\n") == ";")
        #expect(CSVParser.detectDelimiter(in: "a\tb\n1\t2\n") == "\t")
        #expect(CSVParser.detectDelimiter(in: "a|b|c\n1|2|3\n") == "|")
        #expect(CSVParser.detectDelimiter(in: "solo una columna\notra\n") == ",")
        #expect(CSVParser.detectDelimiter(in: "") == ",")
    }

    @Test func delimiterDetectionIgnoresQuotedText() {
        #expect(CSVParser.detectDelimiter(in: "\"a;b;c;d\",x\n\"e;f;g\",y\n") == ",")
    }

    @Test func delimiterDetectionPrefersConsistency() {
        let sample = "nombre;descripción\nAna;uno, dos, tres\nLuis;cuatro\nEva;cinco, seis\n"
        #expect(CSVParser.detectDelimiter(in: sample) == ";")
    }

    @Test func explicitDelimiterWins() {
        let document = CSVParser.parse("a;b,c\n", delimiter: ",")
        #expect(document.rows == [["a;b", "c"]])
        #expect(document.delimiter == ",")
    }

    @Test func decodesUTF8Data() {
        #expect(CSVParser.parse(data: Data("año,café\n".utf8)).rows == [["año", "café"]])
    }

    @Test func fallsBackToWindows1252() {
        let data = Data([0x61, 0xF1, 0x6F, 0x2C, 0x80, 0x0A])
        #expect(CSVParser.parse(data: data).rows == [["año", "€"]])
    }

    @Test func serializesQuotingOnlyWhatNeedsIt() {
        let document = CSVDocument(
            rows: [["simple", "con,coma", "con \"comillas\"", "dos\nlíneas"], ["", "x"]], delimiter: ",",
            lineEnding: .crlf)
        let expected = "simple,\"con,coma\",\"con \"\"comillas\"\"\",\"dos\nlíneas\"\r\n,x\r\n"
        #expect(CSVParser.serialize(document) == expected)
    }

    @Test func serializeUsesTheDocumentDelimiter() {
        let document = CSVDocument(rows: [["a,b", "c;d"]], delimiter: ";", lineEnding: .lf)
        #expect(CSVParser.serialize(document) == "a,b;\"c;d\"\n")
    }

    @Test func roundTripsThroughSerialization() {
        let original = CSVDocument(
            rows: [["a", "b \"c\"", "d\r\ne"], [""], ["", "", "ñ"], ["x|y"]], delimiter: "|", lineEnding: .crlf)
        #expect(CSVParser.parse(CSVParser.serialize(original), delimiter: "|") == original)
    }

    @Test func parsesTwoMegabytesQuickly() {
        let line = "12345,\"Nombre, Apellido\",correo@ejemplo.com,\"texto con \"\"comillas\"\"\",3.14159\n"
        let text = String(repeating: line, count: 2_000_000 / line.utf8.count)
        let clock = ContinuousClock()
        var document = CSVDocument(rows: [], delimiter: ",", lineEnding: .lf)
        let elapsed = clock.measure { document = CSVParser.parse(text) }
        #expect(document.rows.count == 2_000_000 / line.utf8.count)
        #expect(document.rows.last?[3] == "texto con \"comillas\"")
        #expect(elapsed < .seconds(3))
    }

    @Test func aTitleLineDoesNotHideTheDelimiter() {
        let document = CSVParser.parse("Informe de ventas\nfecha;importe\n2024-01-01;10,5\n2024-01-02;7,25\n")
        #expect(document.delimiter == ";")
        #expect(document.rows[2] == ["2024-01-01", "10,5"])
    }

    @Test func fieldsWithCombiningMarksAfterDelimitersRoundTrip() {
        let rows = [["a,\u{301}b", "x\"y\"\u{301}z"], ["2", "3"]]
        let text = CSVParser.serialize(CSVDocument(rows: rows, delimiter: ",", lineEnding: .lf))
        #expect(CSVParser.parse(text, delimiter: ",").rows == rows)
    }

    @Test func decimalCommasDoNotWinOverSemicolons() {
        #expect(CSVParser.detectDelimiter(in: "1,5;2,5;3,5\n4,5;5,5;6,5\n") == ";")
        #expect(CSVParser.detectDelimiter(in: "1,5;2,5\n") == ";")
        #expect(CSVParser.detectDelimiter(in: "1,2,3\n4,5,6\n") == ",")
        #expect(CSVParser.detectDelimiter(in: "a,b;c\nd,e;f\n") == ",")
    }

    @Test func lineEndingsInsideQuotesDoNotDecideTheFileEnding() {
        #expect(CSVParser.parse("\"a\r\nb\",c\nd,e\n").lineEnding == .lf)
        #expect(CSVParser.parse("a,b\rc,d\r").lineEnding == .cr)
    }
}
