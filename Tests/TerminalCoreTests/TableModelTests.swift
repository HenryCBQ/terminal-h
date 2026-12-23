import Foundation
import Testing

@testable import TerminalCore

struct TableModelTests {
    private let rows = [
        ["nombre", "edad", "ciudad"],
        ["Ana", "34", "Bogotá"],
        ["luis", "9", "Medellín"],
        ["Óscar", "", "Cali"],
        ["Bea", "120", "bogota"],
    ]

    @Test func firstRowIsTheHeaderByDefault() {
        let model = TableModel(rows: rows, hasHeader: true)
        #expect(model.headerRow?[1] == "edad")
        #expect(model.order == [1, 2, 3, 4])
        #expect(model.dataRowCount == 4)
        #expect(model.columnCount == 3)
        #expect(model.displayValue(0, column: 0) == "Ana")
    }

    @Test func withoutHeaderEveryRowIsData() {
        var model = TableModel(rows: rows, hasHeader: true)
        model.setHeader(false)
        #expect(model.order == [0, 1, 2, 3, 4])
        #expect(model.headerRow == nil)
    }

    @Test func numbersSortNumericallyAndEmptyCellsGoLast() {
        let model = TableModel(rows: rows, hasHeader: true)
        let ascending = TableModel.sorted(rows: rows, indices: model.order, by: TableSort(column: 1, ascending: true))
        #expect(ascending == [2, 1, 4, 3])
        let descending = TableModel.sorted(rows: rows, indices: model.order, by: TableSort(column: 1, ascending: false))
        #expect(descending == [4, 1, 2, 3])
    }

    @Test func textSortsLikeFinderAndIsStable() {
        let table = [["b"], ["a"], ["B"], ["a"], ["file10"], ["file9"]]
        let sorted = TableModel.sorted(rows: table, indices: Array(0..<6), by: TableSort(column: 0, ascending: true))
        #expect(sorted.map { table[$0][0] } == ["a", "a", "b", "B", "file9", "file10"])
        #expect(sorted[0] == 1 && sorted[1] == 3)
    }

    @Test func commaDecimalsCountAsNumbers() {
        #expect(TableModel.SortKey.number(from: "3,5") == 3.5)
        #expect(TableModel.SortKey.number(from: " -2 ") == -2)
        #expect(TableModel.SortKey.number(from: "1,000.5") == nil)
        #expect(TableModel.SortKey.number(from: "abc") == nil)
        #expect(TableModel.SortKey.number(from: "inf") == nil)
    }

    @Test func filterIgnoresCaseAndAccents() {
        let model = TableModel(rows: rows, hasHeader: true)
        #expect(TableModel.filtered(rows: rows, indices: model.order, text: "BOGOTA") == [1, 4])
        #expect(TableModel.filtered(rows: rows, indices: model.order, text: "oscar") == [3])
        #expect(TableModel.filtered(rows: rows, indices: model.order, text: "  ") == model.order)
        #expect(
            TableModel.order(rows: rows, dataRows: 1..<5, sort: TableSort(column: 0, ascending: false), filter: "o")
                == [3, 4, 1])
    }

    @Test func insertingARowKeepsTheViewOrder() {
        var model = TableModel(rows: rows, hasHeader: true)
        model.setOrder([3, 1, 4, 2])
        model.insertRow(["nuevo"], at: 2, displayPosition: 2)
        #expect(model.rows[2] == ["nuevo"])
        #expect(model.order == [4, 1, 2, 5, 3])
        #expect(model.displayValue(2, column: 0) == "nuevo")
    }

    @Test func removingARowReturnsWhatUndoNeeds() throws {
        var model = TableModel(rows: rows, hasHeader: true)
        model.setOrder([3, 1, 4, 2])
        let result = model.removeRow(1)
        let removed = try #require(result)
        #expect(removed.values == ["Ana", "34", "Bogotá"])
        #expect(removed.displayPosition == 1)
        #expect(model.order == [2, 3, 1])
        model.insertRow(removed.values, at: 1, displayPosition: removed.displayPosition)
        #expect(model.rows == rows)
        #expect(model.order == [3, 1, 4, 2])
    }

    @Test func columnsCanBeInsertedAndRemovedWithTheSortFollowing() {
        var model = TableModel(rows: rows, hasHeader: true)
        model.sort = TableSort(column: 1, ascending: true)
        model.insertColumn(nil, at: 1)
        #expect(model.columnCount == 4)
        #expect(model.rows[1] == ["Ana", "", "34", "Bogotá"])
        #expect(model.sort == TableSort(column: 2, ascending: true))
        let removed = model.removeColumn(1)
        #expect(removed == ["", "", "", "", ""])
        #expect(model.rows == rows)
        #expect(model.sort == TableSort(column: 1, ascending: true))
        _ = model.removeColumn(1)
        #expect(model.sort == nil)
    }

    @Test func editingPadsShortRows() {
        var model = TableModel(rows: [["a", "b", "c"], ["x"]], hasHeader: false)
        model.setValue("z", row: 1, column: 2)
        #expect(model.rows[1] == ["x", "", "z"])
        #expect(model.value(row: 1, column: 1) == "")
    }

    @Test func viewOrderSaveKeepsTheHeaderFirstAndIgnoresTheFilter() {
        var model = TableModel(rows: rows, hasHeader: true)
        model.sort = TableSort(column: 0, ascending: true)
        model.filterText = "bogo"
        let ordered = model.rowsInViewOrder()
        #expect(ordered.map { $0[0] } == ["nombre", "Ana", "Bea", "luis", "Óscar"])
    }

    @Test func aCancelledOrderReturnsNothing() {
        let rows = [["a"], ["b"], ["c"]]
        #expect(TableModel.order(rows: rows, dataRows: 0..<3, sort: nil, filter: "a", isCancelled: { true }) == nil)
        #expect(TableModel.order(rows: rows, dataRows: 0..<3, sort: nil, filter: "a") == [0])
    }

    @Test func textThatLooksLikeNotANumberSortsAsText() {
        #expect(TableModel.SortKey.number(from: "-nan") == nil)
        #expect(TableModel.SortKey.number(from: "+inf") == nil)
    }
}
