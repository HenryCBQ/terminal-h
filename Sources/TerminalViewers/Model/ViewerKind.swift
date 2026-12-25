import Foundation
import TerminalCore

enum ViewerKind: Equatable {
    case text(SyntaxLanguage)
    case json
    case markdown
    case table(delimiter: Character?)
    case spreadsheet
    case external
    case binary

    static let passiveExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp", "ico", "icns", "pdf",
    ]
    static let externalExtensions = passiveExtensions.union([
        "rtf", "docx", "pptx", "mp4", "mov", "m4v", "mp3", "m4a", "wav", "aac", "flac",
    ])
    static let spreadsheetExtensions: Set<String> = ["xlsx", "xlsm"]

    static func detect(fileName: String, sample: Data) -> ViewerKind {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        if externalExtensions.contains(fileExtension) { return .external }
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
        case .spreadsheet, .external, .binary: return false
        }
    }

    static func firstLine(of sample: Data) -> String? {
        let prefix = sample.prefix(512)
        let line = prefix.split(separator: UInt8(ascii: "\n"), maxSplits: 1, omittingEmptySubsequences: false).first
        guard let line else { return nil }
        return String(data: Data(line), encoding: .utf8)
    }
}
