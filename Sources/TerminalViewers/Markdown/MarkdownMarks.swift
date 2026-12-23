import Foundation

final class MarkdownHeadingMark: NSObject {
    let text: String

    init(_ text: String) {
        self.text = text
    }
}

struct MarkdownTaskMarker {
    static let prefixLength = 4

    let isChecked: Bool

    init?(prefixOf text: String) {
        let head = text.prefix(Self.prefixLength)
        switch head {
        case "[ ] ": isChecked = false
        case "[x] ", "[X] ": isChecked = true
        default: return nil
        }
    }
}
