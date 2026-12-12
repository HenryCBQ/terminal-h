import Foundation
import TerminalCore
import Testing

@testable import TerminalViewers

struct ViewerCopyTests {
    @Test func countsUseSpanishThousandsSeparators() {
        #expect(CountFormat.grouped(7) == "7")
        #expect(CountFormat.grouped(1204) == "1.204")
        #expect(CountFormat.grouped(1_234_567) == "1.234.567")
        #expect(CountFormat.counted(1, singular: "fila", plural: "filas") == "1 fila")
    }

    @Test func byteSizesUseADecimalComma() {
        #expect(CountFormat.byteSize(512) == "512 bytes")
        #expect(CountFormat.byteSize(2048) == "2 KB")
        #expect(CountFormat.byteSize(2_411_724) == "2,3 MB")
    }

    @Test func descriptionsMatchTheStatusBar() {
        #expect(
            ViewerCopy.textDescription(
                language: .swift, lineCount: 1204, encoding: .utf8(byteOrderMark: false), lineEnding: .lf,
                isTruncated: false) == "Swift · 1.204 líneas")
        #expect(
            ViewerCopy.textDescription(
                language: .plain, lineCount: 1, encoding: .latin1, lineEnding: .crlf, isTruncated: true)
                == "Texto · 1 línea · ISO Latin 1 · CRLF · solo lectura")
        #expect(
            ViewerCopy.tableDescription(kindName: "CSV", visibleRows: 3200, totalRows: 3200, columns: 8)
                == "CSV · 3.200 filas × 8 columnas")
        #expect(
            ViewerCopy.tableDescription(kindName: "CSV", visibleRows: 12, totalRows: 3200, columns: 1)
                == "CSV · 12 de 3.200 filas × 1 columna")
        #expect(ViewerCopy.jsonDescription(issue: nil, isFormatted: false) == "JSON válido")
        #expect(
            ViewerCopy.jsonDescription(issue: JSONIssue(line: 4, column: 2, message: "x"), isFormatted: false)
                == "JSON con error en la línea 4")
        #expect(
            ViewerCopy.jsonError(JSONIssue(line: 4, column: 2, message: "falta una coma"))
                == "Error en la línea 4, columna 2: falta una coma")
        #expect(ViewerCopy.pdfDescription(pages: 12) == "PDF · 12 páginas")
        #expect(ViewerCopy.imageDescription(width: 1920, height: 1080) == "Imagen · 1920 × 1080")
        #expect(ViewerCopy.rowCount(visible: 5, total: 5) == "5 filas")
    }
}
