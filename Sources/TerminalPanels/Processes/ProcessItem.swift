import Foundation
import SystemProbe
import TerminalCore

final class ProcessItem: NSObject {
    let id: String
    var node: ProcessNode
    var children: [ProcessItem] = []

    init(id: String, node: ProcessNode) {
        self.id = id
        self.node = node
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? ProcessItem)?.id == id
    }

    override var hash: Int { id.hashValue }
}

extension ProcessItem {
    static let empty = ProcessItem(
        id: "", node: .group(ProcessGroup(bundle: AppBundle(path: "", name: ""), members: [], children: [])))
}
