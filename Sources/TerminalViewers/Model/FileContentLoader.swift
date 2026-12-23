import DataFormats
import Foundation
import TerminalCore

enum FileContentLoader {
    enum PreparedContent {
        case missing
        case text(ViewerKind, DecodedText, FileLoadPlan, fileSize: Int64)
        case table(TableSource, FileLoadPlan, fileSize: Int64)
        case image(DecodedImage)
        case pdf
        case binary(size: Int64)
        case failure(title: String, detail: String, kind: String)
    }

    static func prepare(_ url: URL, stamp: FileStamp?) -> PreparedContent {
        guard let stamp else { return .missing }
        let kind = ViewerKind.detect(fileName: url.lastPathComponent, sample: FileLoadPlan.sample(of: url))
        let plan = FileLoadPlan.plan(fileSize: stamp.size, kind: kind)
        switch kind {
        case .text, .json, .markdown:
            return prepareText(url, kind: kind, plan: plan, fileSize: stamp.size)
        case .table(let delimiter):
            do {
                return .table(
                    try TableSource.csv(url: url, delimiter: delimiter, plan: plan), plan, fileSize: stamp.size)
            } catch {
                return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
            }
        case .spreadsheet:
            do {
                return .table(try TableSource.spreadsheet(url: url), plan, fileSize: stamp.size)
            } catch let error as XLSXError {
                return .failure(title: ViewerCopy.spreadsheetErrorTitle, detail: error.message, kind: "XLSX")
            } catch {
                return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
            }
        case .image:
            if let decoded = ImageViewer.decode(url) { return .image(decoded) }
            if url.pathExtension.lowercased() == "svg" {
                return prepareText(url, kind: .text(.xml), plan: plan, fileSize: stamp.size)
            }
            return .failure(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.imageErrorDetail, kind: "Imagen")
        case .pdf:
            return .pdf
        case .binary:
            return .binary(size: stamp.size)
        }
    }

    private static func prepareText(_ url: URL, kind: ViewerKind, plan: FileLoadPlan, fileSize: Int64)
        -> PreparedContent
    {
        do {
            let decoded = TextFileCodec.decode(try FileLoadPlan.read(url, plan: plan))
            return .text(kind, decoded, plan, fileSize: fileSize)
        } catch {
            return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
        }
    }
}
