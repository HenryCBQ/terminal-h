import Foundation
import TerminalCore

enum ViewerKind: Equatable {
    case text(SyntaxLanguage)
    case json
    case markdown
    case table(delimiter: Character?)
    case spreadsheet
    case image
    case pdf
    case binary

    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp", "ico", "icns", "svg",
    ]
    static let spreadsheetExtensions: Set<String> = ["xlsx", "xlsm"]

    static func detect(fileName: String, sample: Data) -> ViewerKind {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        if imageExtensions.contains(fileExtension) { return .image }
        if fileExtension == "pdf" { return .pdf }
        if spreadsheetExtensions.contains(fileExtension) { return .spreadsheet }
        if BinarySniffer.isBinary(sample) { return .binary }
        switch fileExtension {
        case "csv": return .table(delimiter: nil)
        case "tsv", "tab": return .table(delimiter: "\t")
        default: break
        }
        let language = SyntaxLanguage.detect(fileName: fileName, firstLine: firstLine(of: sample))
        switch language {
        case .json: return .json
        case .markdown: return .markdown
        default: return .text(language)
        }
    }

    var isTextual: Bool {
        switch self {
        case .text, .json, .markdown, .table: return true
        case .spreadsheet, .image, .pdf, .binary: return false
        }
    }

    static func firstLine(of sample: Data) -> String? {
        let prefix = sample.prefix(512)
        let line = prefix.split(separator: UInt8(ascii: "\n"), maxSplits: 1, omittingEmptySubsequences: false).first
        guard let line else { return nil }
        return String(data: Data(line), encoding: .utf8)
    }
}
