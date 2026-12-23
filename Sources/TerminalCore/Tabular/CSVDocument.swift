import Foundation

public enum CSVLineEnding: Sendable {
    case lf
    case crlf
    case cr

    var text: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }
}

public struct CSVDocument: Equatable, Sendable {
    public var rows: [[String]]
    public var delimiter: Character
    public var lineEnding: CSVLineEnding

    public var columnCount: Int {
        rows.reduce(0) { max($0, $1.count) }
    }

    public init(rows: [[String]], delimiter: Character, lineEnding: CSVLineEnding) {
        self.rows = rows
        self.delimiter = delimiter
        self.lineEnding = lineEnding
    }
}
