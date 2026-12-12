import Foundation

struct VTPathCandidate: Equatable {
    let path: String
    let line: Int?
}

struct VTFileLink: Equatable {
    let file: URL
    let line: Int?

    init(url: URL) {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let fragment = components?.fragment
        components?.fragment = nil
        file = components?.url ?? url
        line = fragment.flatMap { $0.hasPrefix("L") ? Int($0.dropFirst()) : nil }
    }
}

enum VTPathDetector {
    private static let pattern = try? NSRegularExpression(
        pattern: #"(?:~|\.{1,2})?/?[\p{L}\p{N}_.@+\-]+(?:/[\p{L}\p{N}_.@+\-]+)*/?(?::(\d+))?(?::\d+)?"#)
    private static let trailingPunctuation = Set(".,;:!?'\")]")

    static func candidate(in cells: [VTCell], column: Int) -> VTPathCandidate? {
        var text = ""
        var columns: [Int] = []
        for (index, cell) in cells.enumerated() where !cell.attributes.contains(.spacer) {
            let piece = cell.text.isEmpty ? " " : cell.text
            for _ in piece.utf16 { columns.append(index) }
            text += piece
        }
        return candidate(in: text, columns: columns, column: column)
    }

    static func candidate(in text: String, columns: [Int], column: Int) -> VTPathCandidate? {
        guard let pattern else { return nil }
        let source = text as NSString
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            guard match.range.location < columns.count else { continue }
            let first = columns[match.range.location]
            let last = columns[min(match.range.location + match.range.length - 1, columns.count - 1)]
            guard (first...last).contains(column) else { continue }
            var raw = source.substring(with: match.range)
            var line: Int?
            let lineRange = match.range(at: 1)
            if lineRange.location != NSNotFound {
                line = Int(source.substring(with: lineRange))
                raw = String(raw[..<(raw.firstIndex(of: ":") ?? raw.endIndex)])
            }
            while let character = raw.last, trailingPunctuation.contains(character), raw.count > 1 { raw.removeLast() }
            guard raw.contains("/") || raw.contains(".") else { return nil }
            return VTPathCandidate(path: raw, line: line)
        }
        return nil
    }

    static func resolve(
        _ candidate: VTPathCandidate, workingDirectory: String?,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        var path = candidate.path
        if path == "~" || path.hasPrefix("~/") {
            path = NSHomeDirectory() + path.dropFirst()
        } else if !path.hasPrefix("/") {
            guard let workingDirectory else { return nil }
            path = (workingDirectory as NSString).appendingPathComponent(path)
        }
        path = (path as NSString).standardizingPath
        guard fileExists(path) else { return nil }
        var components = URLComponents(url: URL(fileURLWithPath: path), resolvingAgainstBaseURL: false)
        if let line = candidate.line { components?.fragment = "L\(line)" }
        return components?.url
    }
}
