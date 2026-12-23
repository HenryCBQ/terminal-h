import Foundation

final class SheetReader: XMLElementReader {
    struct Context {
        let sharedStrings: [String]
        let dateStyles: [Int: XLSXDateKind]
        let usesDate1904: Bool
    }

    enum Limits {
        static let maximumColumn = 16384
        static let maximumRow = 1_048_576
        static let maximumCells = 4_000_000
    }

    private let context: Context
    private(set) var rows: [[String]] = []
    private var currentRow: [String] = []
    private var currentRowIndex = 0
    private var nextRowIndex = 0
    private var nextColumnIndex = 0
    private var cellColumn = 0
    private var cellType = ""
    private var cellStyle = 0
    private var cellValue = ""
    private var inlineText = ""
    private var insideValue = false
    private var insideInlineText = false
    private var insideInlineString = false
    private var phoneticDepth = 0
    private var cellBudget = Limits.maximumCells

    static func rowIndex(_ declared: String) -> Int? {
        guard let row = Int(declared), (1...Limits.maximumRow).contains(row) else { return nil }
        return row - 1
    }

    init(context: Context) {
        self.context = context
    }

    override func start(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "row":
            let declared = Self.attribute(attributes, "r").flatMap(Self.rowIndex)
            currentRowIndex = min(max(declared ?? nextRowIndex, nextRowIndex), Limits.maximumRow - 1)
            currentRow = []
            nextColumnIndex = 0
        case "c":
            let reference = Self.attribute(attributes, "r").flatMap(CellReference.columnIndex)
            cellColumn = min(reference ?? nextColumnIndex, Limits.maximumColumn - 1)
            cellType = Self.attribute(attributes, "t") ?? ""
            cellStyle = Self.attribute(attributes, "s").flatMap(Int.init) ?? 0
            cellValue = ""
            inlineText = ""
        case "v":
            insideValue = true
        case "is":
            insideInlineString = true
        case "rPh":
            phoneticDepth += 1
        case "t":
            insideInlineText = insideInlineString && phoneticDepth == 0
        default:
            break
        }
    }

    override func end(_ name: String) {
        switch name {
        case "row":
            storeRow()
        case "c":
            storeCell()
        case "v":
            insideValue = false
        case "is":
            insideInlineString = false
        case "rPh":
            phoneticDepth = max(0, phoneticDepth - 1)
        case "t":
            insideInlineText = false
        default:
            break
        }
    }

    override func text(_ string: String) {
        if insideValue {
            cellValue += string
        } else if insideInlineText {
            inlineText += string
        }
    }

    func finishedRows() -> [[String]] {
        var trimmed = rows
        while let last = trimmed.last, last.allSatisfy(\.isEmpty) {
            trimmed.removeLast()
        }
        return trimmed
    }

    private func storeCell() {
        let text = displayText()
        if cellColumn >= currentRow.count {
            cellBudget -= cellColumn - currentRow.count + 1
            guard cellBudget >= 0 else {
                fail(XLSXError.tooLarge)
                return
            }
            currentRow.append(contentsOf: repeatElement("", count: cellColumn - currentRow.count + 1))
        }
        currentRow[cellColumn] = text
        nextColumnIndex = cellColumn + 1
    }

    private func storeRow() {
        while let last = currentRow.last, last.isEmpty {
            currentRow.removeLast()
        }
        if !currentRow.isEmpty {
            if currentRowIndex >= rows.count {
                rows.append(contentsOf: repeatElement([], count: currentRowIndex - rows.count + 1))
            }
            rows[currentRowIndex] = currentRow
        }
        nextRowIndex = currentRowIndex + 1
    }

    private func displayText() -> String {
        switch cellType {
        case "s":
            guard let index = Int(cellValue.trimmingCharacters(in: .whitespaces)),
                context.sharedStrings.indices.contains(index)
            else { return "" }
            return context.sharedStrings[index]
        case "inlineStr":
            return OOXMLText.unescape(inlineText)
        case "str", "e", "d":
            return OOXMLText.unescape(cellValue)
        case "b":
            return cellValue.trimmingCharacters(in: .whitespaces) == "1" ? "VERDADERO" : "FALSO"
        default:
            return numericText()
        }
    }

    private func numericText() -> String {
        let raw = cellValue.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, let number = Double(raw) else { return raw }
        if let kind = context.dateStyles[cellStyle],
            let date = XLSXDateFormat.format(serial: number, date1904: context.usesDate1904, kind: kind)
        {
            return date
        }
        return NumberText.format(number)
    }
}

enum NumberText {
    static let largestExactInteger = 9_007_199_254_740_992.0

    static func format(_ number: Double) -> String {
        if number == 0 { return "0" }
        if number.rounded() == number && abs(number) < largestExactInteger {
            return String(Int64(number))
        }
        return "\(number)"
    }
}

enum CellReference {
    static func columnIndex(_ reference: String) -> Int? {
        var column = 0
        var letters = 0
        for scalar in reference.unicodeScalars {
            let value = scalar.value
            switch value {
            case 65...90: column = column * 26 + Int(value - 64)
            case 97...122: column = column * 26 + Int(value - 96)
            case 36: continue
            default:
                guard letters > 0 else { return nil }
                return column - 1
            }
            letters += 1
            if letters > 3 { return nil }
        }
        return letters > 0 ? column - 1 : nil
    }
}
