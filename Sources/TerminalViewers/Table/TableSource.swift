import DataFormats
import Foundation
import TerminalCore

struct TableSheet {
    let name: String
    let rows: [[String]]
}

struct TableSource {
    let kindName: String
    let sheets: [TableSheet]
    let isEditable: Bool
    let delimiter: Character
    let lineEnding: LineEnding
    let encoding: TextEncoding

    static func csv(url: URL, delimiter: Character?, plan: FileLoadPlan) throws -> TableSource {
        let data = try FileLoadPlan.read(url, plan: plan)
        let decoded = TextFileCodec.decode(data)
        let document = CSVParser.parse(decoded.text, delimiter: delimiter)
        let fileExtension = url.pathExtension.lowercased()
        let kindName = document.delimiter == "\t" || fileExtension == "tsv" || fileExtension == "tab" ? "TSV" : "CSV"
        return TableSource(
            kindName: kindName, sheets: [TableSheet(name: url.lastPathComponent, rows: document.rows)],
            isEditable: !plan.isTruncated, delimiter: document.delimiter, lineEnding: decoded.lineEnding,
            encoding: decoded.encoding)
    }

    static func spreadsheet(url: URL) throws -> TableSource {
        let workbook = try XLSXWorkbook(url: url)
        let sheets = workbook.sheets.map { TableSheet(name: $0.name, rows: $0.rows) }
        return TableSource(
            kindName: "XLSX", sheets: sheets.isEmpty ? [TableSheet(name: "—", rows: [])] : sheets, isEditable: false,
            delimiter: ",", lineEnding: .lf, encoding: .utf8(byteOrderMark: false))
    }

    func serialized(rows: [[String]]) -> Data {
        let csvLineEnding: CSVLineEnding = lineEnding == .crlf ? .crlf : .lf
        let text = CSVParser.serialize(CSVDocument(rows: rows, delimiter: delimiter, lineEnding: csvLineEnding))
        return TextFileCodec.encode(text, encoding: encoding, lineEnding: .lf).0
    }
}
