import Foundation

struct FileEntry: Equatable, Sendable {
    let name: String
    let url: URL
    let isDirectory: Bool
    let isPackage: Bool

    var isExpandable: Bool { isDirectory && !isPackage }
}

enum FileNameOrdering {
    static func areInIncreasingOrder(_ lhs: FileEntry, _ rhs: FileEntry) -> Bool {
        if lhs.isExpandable != rhs.isExpandable { return lhs.isExpandable }
        return areInIncreasingOrder(lhs.name, rhs.name)
    }

    static func areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool {
        switch lhs.localizedStandardCompare(rhs) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: lhs < rhs
        }
    }

    static func sorted(_ entries: [FileEntry]) -> [FileEntry] {
        entries.sorted(by: areInIncreasingOrder)
    }
}
