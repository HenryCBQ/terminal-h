import Foundation

public struct TableSort: Equatable, Sendable {
    public let column: Int
    public let ascending: Bool

    public init(column: Int, ascending: Bool) {
        self.column = column
        self.ascending = ascending
    }
}

public struct TableModel {
    public var rows: [[String]]
    public var hasHeader: Bool
    public private(set) var order: [Int]
    public private(set) var columnCount: Int
    public var sort: TableSort?
    public var filterText = ""

    public init(rows: [[String]], hasHeader: Bool) {
        self.rows = rows
        self.hasHeader = hasHeader && !rows.isEmpty
        columnCount = rows.reduce(0) { max($0, $1.count) }
        order = []
        order = Array(dataRows)
    }

    public var dataRows: Range<Int> {
        let first = hasHeader ? min(1, rows.count) : 0
        return first..<rows.count
    }

    public var dataRowCount: Int { dataRows.count }

    public var headerRow: [String]? {
        hasHeader ? rows.first : nil
    }

    public func value(row: Int, column: Int) -> String {
        Self.cell(rows[row], column)
    }

    public func displayValue(_ displayRow: Int, column: Int) -> String {
        Self.cell(rows[order[displayRow]], column)
    }

    public func displayRow(of row: Int) -> Int? {
        order.firstIndex(of: row)
    }

    public mutating func setOrder(_ newOrder: [Int]) {
        order = newOrder
    }

    public mutating func setHeader(_ enabled: Bool) {
        hasHeader = enabled && !rows.isEmpty
        order = Array(dataRows)
    }

    public func isValid(displayRow: Int) -> Bool {
        order.indices.contains(displayRow) && rows.indices.contains(order[displayRow])
    }

    public mutating func setValue(_ value: String, row: Int, column: Int) {
        guard row < rows.count else { return }
        if rows[row].count <= column {
            rows[row].append(contentsOf: repeatElement("", count: column + 1 - rows[row].count))
        }
        rows[row][column] = value
        columnCount = max(columnCount, column + 1)
    }

    public mutating func insertRow(_ values: [String], at row: Int, displayPosition: Int) {
        let row = min(max(row, 0), rows.count)
        rows.insert(values, at: row)
        for index in order.indices where order[index] >= row {
            order[index] += 1
        }
        order.insert(row, at: min(max(displayPosition, 0), order.count))
        columnCount = max(columnCount, values.count)
    }

    @discardableResult
    public mutating func removeRow(_ row: Int) -> (values: [String], displayPosition: Int)? {
        guard rows.indices.contains(row) else { return nil }
        let values = rows.remove(at: row)
        let position = order.firstIndex(of: row) ?? order.count
        order.removeAll { $0 == row }
        for index in order.indices where order[index] > row {
            order[index] -= 1
        }
        return (values, position)
    }

    public mutating func insertColumn(_ values: [String]?, at column: Int) {
        let column = min(max(column, 0), columnCount)
        for row in rows.indices {
            if rows[row].count < column {
                rows[row].append(contentsOf: repeatElement("", count: column - rows[row].count))
            }
            let value = values.flatMap { row < $0.count ? $0[row] : nil } ?? ""
            rows[row].insert(value, at: column)
        }
        columnCount += 1
        if let sort, sort.column >= column {
            self.sort = TableSort(column: sort.column + 1, ascending: sort.ascending)
        }
    }

    @discardableResult
    public mutating func removeColumn(_ column: Int) -> [String] {
        guard column >= 0, column < columnCount else { return [] }
        var removed: [String] = []
        removed.reserveCapacity(rows.count)
        for row in rows.indices {
            removed.append(column < rows[row].count ? rows[row].remove(at: column) : "")
        }
        columnCount -= 1
        if let sort {
            if sort.column == column {
                self.sort = nil
            } else if sort.column > column {
                self.sort = TableSort(column: sort.column - 1, ascending: sort.ascending)
            }
        }
        return removed
    }

    public func rowsInViewOrder() -> [[String]] {
        let ordered = Self.order(rows: rows, dataRows: dataRows, sort: sort, filter: "") ?? Array(dataRows)
        return (headerRow.map { [$0] } ?? []) + ordered.map { rows[$0] }
    }

    public static func cell(_ row: [String], _ column: Int) -> String {
        column < row.count ? row[column] : ""
    }

    public static let cancellationStride = 2048

    public static func order(
        rows: [[String]], dataRows: Range<Int>, sort: TableSort?, filter: String,
        isCancelled: () -> Bool = { false }
    ) -> [Int]? {
        var indices = Array(dataRows)
        if !filter.isEmpty {
            guard let kept = filtered(rows: rows, indices: indices, text: filter, isCancelled: isCancelled) else {
                return nil
            }
            indices = kept
        }
        if let sort {
            guard !isCancelled() else { return nil }
            indices = sorted(rows: rows, indices: indices, by: sort)
        }
        return isCancelled() ? nil : indices
    }

    public static func filtered(
        rows: [[String]], indices: [Int], text: String, isCancelled: () -> Bool = { false }
    ) -> [Int]? {
        let needle = text.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return indices }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var kept: [Int] = []
        for (position, index) in indices.enumerated() {
            if position.isMultiple(of: cancellationStride), isCancelled() { return nil }
            if rows[index].contains(where: { $0.range(of: needle, options: options) != nil }) { kept.append(index) }
        }
        return kept
    }

    public static func sorted(rows: [[String]], indices: [Int], by sort: TableSort) -> [Int] {
        let keys = indices.map { SortKey(text: cell(rows[$0], sort.column)) }
        let positions = Array(keys.indices).sorted { left, right in
            let leftKey = keys[left]
            let rightKey = keys[right]
            if leftKey.text.isEmpty != rightKey.text.isEmpty { return rightKey.text.isEmpty }
            let result = leftKey.compare(to: rightKey)
            if result == .orderedSame { return indices[left] < indices[right] }
            return sort.ascending ? result == .orderedAscending : result == .orderedDescending
        }
        return positions.map { indices[$0] }
    }

    public struct SortKey {
        public let text: String
        public let number: Double?

        public init(text: String) {
            self.text = text
            number = Self.number(from: text)
        }

        public func compare(to other: SortKey) -> ComparisonResult {
            switch (text.isEmpty, other.text.isEmpty) {
            case (true, true): return .orderedSame
            case (true, false): return .orderedDescending
            case (false, true): return .orderedAscending
            case (false, false): break
            }
            switch (number, other.number) {
            case (let left?, let right?):
                if left == right { return .orderedSame }
                return left < right ? .orderedAscending : .orderedDescending
            case (.some, nil): return .orderedAscending
            case (nil, .some): return .orderedDescending
            case (nil, nil): return text.localizedStandardCompare(other.text)
            }
        }

        public static func number(from text: String) -> Double? {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard let first = trimmed.utf8.first,
                first == UInt8(ascii: "-") || first == UInt8(ascii: "+") || first == UInt8(ascii: ".")
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first)
            else { return nil }
            if let value = Double(trimmed) { return value.isFinite ? value : nil }
            let commas = trimmed.utf8.filter { $0 == UInt8(ascii: ",") }.count
            guard commas == 1, !trimmed.contains(".") else { return nil }
            return Double(trimmed.replacingOccurrences(of: ",", with: "."))
        }
    }
}
