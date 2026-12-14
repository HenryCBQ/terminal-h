import DataFormats
import Foundation
import TerminalCore

struct TableSheet {
    let name: String
    let rows: [[String]]
}

struct TableSource {
    enum Format: Equatable {
        case delimited
        case workbook(Data)
    }

    static let maximumEditableWorkbookBytes = 64 << 20

    let kindName: String
    var sheets: [TableSheet]
    let isEditable: Bool
    let delimiter: Character
    let lineEnding: LineEnding
    var encoding: TextEncoding
    var format: Format = .delimited

    var isWorkbook: Bool {
        if case .workbook = format { return true }
        return false
    }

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
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw XLSXError(error.localizedDescription)
        }
        return try spreadsheet(data: data)
    }

    static func spreadsheet(data: Data) throws -> TableSource {
        let workbook = try XLSXWorkbook(data: data)
        let sheets = workbook.sheets.map { TableSheet(name: $0.name, rows: $0.rows) }
        return TableSource(
            kindName: "XLSX", sheets: sheets.isEmpty ? [TableSheet(name: "—", rows: [])] : sheets,
            isEditable: !sheets.isEmpty && data.count <= maximumEditableWorkbookBytes, delimiter: ",", lineEnding: .lf,
            encoding: .utf8(byteOrderMark: false), format: .workbook(data))
    }

    func serializedWorkbook(sheets edited: [Int: [[String]]]) throws -> Data {
        guard case .workbook(let original) = format else { throw XLSXError(ViewerCopy.readOnly) }
        return try XLSXEditor.save(edited, into: original)
    }

    func serialized(rows: [[String]]) throws -> Data {
        let csvLineEnding: CSVLineEnding = lineEnding == .crlf ? .crlf : .lf
        let text = CSVParser.serialize(CSVDocument(rows: rows, delimiter: delimiter, lineEnding: csvLineEnding))
        guard let data = TextFileCodec.encode(text, encoding: encoding, lineEnding: .lf) else {
            throw UnrepresentableTextError(encoding: encoding)
        }
        return data
    }
}
