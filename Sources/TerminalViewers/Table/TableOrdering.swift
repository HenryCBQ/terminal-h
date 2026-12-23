import Foundation
import TerminalCore

final class TableOrdering {
    private static let queue = DispatchQueue(label: "terminal-h.viewers.table", qos: .userInitiated)

    private var current: CancellationFlag?

    deinit {
        current?.cancel()
    }

    func cancel() {
        current?.cancel()
        current = nil
    }

    func compute(for model: TableModel, then apply: @escaping ([Int]) -> Void) {
        cancel()
        let sort = model.sort
        let filter = model.filterText
        let dataRows = model.dataRows
        guard sort != nil || !filter.isEmpty else {
            apply(Array(dataRows))
            return
        }
        let rows = model.rows
        let ticket = CancellationFlag()
        current = ticket
        Self.queue.async {
            let order = TableModel.order(
                rows: rows, dataRows: dataRows, sort: sort, filter: filter, isCancelled: { ticket.isCancelled })
            guard let order else { return }
            DispatchQueue.main.async {
                if !ticket.isCancelled { apply(order) }
            }
        }
    }
}
