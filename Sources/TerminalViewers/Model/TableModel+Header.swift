import Foundation
import TerminalCore

extension TableModel {
    func headerTitle(_ column: Int) -> String {
        guard let header = headerRow, column < header.count, !header[column].isEmpty else {
            return ViewerCopy.columnLetter(column)
        }
        return header[column]
    }
}
