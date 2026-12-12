import Foundation

enum VTLinkDetector {
    private static let pattern = try? NSRegularExpression(
        pattern: #"(?:https?|ftp|file)://[^\s<>"'`]+|mailto:[^\s<>"'`]+|www\.[A-Za-z0-9-]+\.[^\s<>"'`]+"#)
    private static let trailingPunctuation = Set(".,;:!?'\"")

    static func url(in cells: [VTCell], column: Int) -> URL? {
        var text = ""
        var columns: [Int] = []
        for (index, cell) in cells.enumerated() where !cell.attributes.contains(.spacer) {
            let piece = cell.text.isEmpty ? " " : cell.text
            for _ in piece.utf16 { columns.append(index) }
            text += piece
        }
        return url(in: text, columns: columns, column: column)
    }

    static func url(in text: String, columns: [Int], column: Int) -> URL? {
        guard let pattern else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: range) {
            let trimmed = trim(match.range, in: text as NSString)
            guard trimmed.length > 0, trimmed.location < columns.count else { continue }
            let first = columns[trimmed.location]
            let last = columns[min(trimmed.location + trimmed.length - 1, columns.count - 1)]
            guard (first...last).contains(column) else { continue }
            let candidate = (text as NSString).substring(with: trimmed)
            return URL(string: candidate.hasPrefix("www.") ? "https://" + candidate : candidate)
        }
        return nil
    }

    private static func trim(_ range: NSRange, in text: NSString) -> NSRange {
        var length = range.length
        while length > 0 {
            let last = text.substring(with: NSRange(location: range.location + length - 1, length: 1))
            if let character = last.first, trailingPunctuation.contains(character) {
                length -= 1
            } else if last == ")" {
                let body = text.substring(with: NSRange(location: range.location, length: length))
                let opens = body.filter { $0 == "(" }.count
                let closes = body.filter { $0 == ")" }.count
                guard closes > opens else { break }
                length -= 1
            } else {
                break
            }
        }
        return NSRange(location: range.location, length: length)
    }
}
