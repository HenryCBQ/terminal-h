import Foundation
import TerminalCore

extension FileLoadPlan {
    static func plan(fileSize: Int64, kind: ViewerKind) -> FileLoadPlan {
        if case .table = kind {
            return plan(fileSize: fileSize, isTextual: kind.isTextual, truncatedLength: truncatedTableLength)
        }
        return plan(fileSize: fileSize, isTextual: kind.isTextual)
    }

    static func sample(of url: URL) -> Data {
        sample(of: url, length: BinarySniffer.sniffLength)
    }
}
