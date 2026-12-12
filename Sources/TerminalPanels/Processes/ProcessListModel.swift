import Foundation
import SystemProbe

enum ProcessSortKey: String, CaseIterable {
    case name, ports, cpu, memory, pid

    var defaultAscending: Bool {
        switch self {
        case .name, .pid, .ports: true
        case .cpu, .memory: false
        }
    }
}

struct ProcessSort: Equatable {
    var key: ProcessSortKey
    var ascending: Bool

    static let standard = ProcessSort(key: .cpu, ascending: false)
}

struct ProcessRow: Equatable {
    let entry: ProcessEntry
    let isInTerminal: Bool
    var ports: [UInt16] = []
    var bundle: AppBundle?

    var isAppMain: Bool { bundle?.isMainExecutable(entry.path) ?? false }
}

struct ProcessGroup: Equatable {
    let bundle: AppBundle
    let members: [ProcessRow]
    let children: [ProcessRow]

    var cpu: Double { members.reduce(0) { $0 + $1.entry.cpu } }
    var memory: UInt64 { members.reduce(0) { $0 + $1.entry.memory } }
    var ports: [UInt16] { Set(members.flatMap(\.ports)).sorted() }
    var isInTerminal: Bool { members.contains(where: \.isInTerminal) }
    var mainPIDs: [Int32] { members.filter(\.isAppMain).map(\.entry.pid).sorted() }
    var terminationPIDs: [Int32] {
        let main = mainPIDs
        return main.isEmpty ? members.map(\.entry.pid).sorted() : main
    }
}

enum ProcessNode: Equatable {
    case group(ProcessGroup)
    case process(ProcessRow)

    var id: String {
        switch self {
        case .group(let group): "app:" + group.bundle.path
        case .process(let row): "pid:" + String(row.entry.pid)
        }
    }

    var visibleProcessCount: Int {
        switch self {
        case .group(let group): group.children.count
        case .process: 1
        }
    }
}

enum ProcessListModel {
    private struct SortValues {
        let name: String
        let cpu: Double
        let memory: UInt64
        let pid: Int32
        let ports: [UInt16]

        init(_ row: ProcessRow) {
            name = row.entry.name
            cpu = row.entry.cpu
            memory = row.entry.memory
            pid = row.entry.pid
            ports = row.ports
        }

        init(_ group: ProcessGroup) {
            name = group.bundle.name
            cpu = group.cpu
            memory = group.memory
            pid = group.mainPIDs.first ?? group.members.map(\.entry.pid).min() ?? 0
            ports = group.ports
        }

        init(_ node: ProcessNode) {
            switch node {
            case .group(let group): self.init(group)
            case .process(let row): self.init(row)
            }
        }
    }

    static let minimumGroupSize = 2
    static let visiblePortLimit = 3

    static func terminalProcesses(roots: [Int32], in entries: [ProcessEntry]) -> Set<Int32> {
        guard !roots.isEmpty else { return [] }
        var children: [Int32: [Int32]] = [:]
        for entry in entries where entry.pid != entry.parentPID {
            children[entry.parentPID, default: []].append(entry.pid)
        }
        let known = Set(entries.map(\.pid))
        var marked = Set<Int32>()
        var pending = roots.filter { $0 > 1 && known.contains($0) }
        while let pid = pending.popLast() {
            guard marked.insert(pid).inserted else { continue }
            pending.append(contentsOf: children[pid] ?? [])
        }
        return marked
    }

    static func rows(
        _ entries: [ProcessEntry], ports: [Int32: [UInt16]] = [:], terminalPIDs: Set<Int32>, filter: String,
        onlyTerminals: Bool, sort: ProcessSort
    ) -> [ProcessRow] {
        let query = normalized(filter)
        return candidates(entries, ports: ports, terminalPIDs: terminalPIDs, onlyTerminals: onlyTerminals)
            .filter { matches($0, query: query) }
            .sorted { areInIncreasingOrder($0, $1, sort: sort) }
    }

    static func nodes(
        _ entries: [ProcessEntry], ports: [Int32: [UInt16]] = [:], terminalPIDs: Set<Int32>, filter: String,
        onlyTerminals: Bool, sort: ProcessSort
    ) -> [ProcessNode] {
        let query = normalized(filter)
        let all = candidates(entries, ports: ports, terminalPIDs: terminalPIDs, onlyTerminals: onlyTerminals)
        let byBundle = Dictionary(grouping: all.filter { $0.bundle != nil }) { $0.bundle?.path ?? "" }
        var nodes: [ProcessNode] = []
        for row in all {
            guard let bundle = row.bundle, let members = byBundle[bundle.path], members.count >= minimumGroupSize
            else {
                if matches(row, query: query) { nodes.append(.process(row)) }
                continue
            }
            guard members.first?.entry.pid == row.entry.pid else { continue }
            let children = matches(bundle.name, query: query) ? members : members.filter { matches($0, query: query) }
            guard !children.isEmpty else { continue }
            let sortedChildren = children.sorted { areInIncreasingOrder($0, $1, sort: sort) }
            nodes.append(.group(ProcessGroup(bundle: bundle, members: members, children: sortedChildren)))
        }
        return nodes.sorted { lhs, rhs in
            let left = SortValues(lhs)
            let right = SortValues(rhs)
            let tieBreak = left.pid == right.pid ? lhs.id < rhs.id : left.pid < right.pid
            return isOrdered(left, right, sort: sort, tieBreak: tieBreak)
        }
    }

    static func matches(_ entry: ProcessEntry, query: String) -> Bool {
        matches(ProcessRow(entry: entry, isInTerminal: false), query: normalized(query))
    }

    static func matches(_ row: ProcessRow, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if matches(row.entry.name, query: query) { return true }
        if String(row.entry.pid).hasPrefix(query) { return true }
        let port = query.hasPrefix(":") ? String(query.dropFirst()) : query
        guard !port.isEmpty, port.allSatisfy(\.isASCIIDigit) else { return false }
        return row.ports.contains { String($0).hasPrefix(port) }
    }

    static func portList(_ ports: [UInt16], limit: Int = visiblePortLimit) -> String {
        guard !ports.isEmpty else { return "" }
        let shown = ports.prefix(max(1, limit)).map { ":" + String($0) }.joined(separator: ", ")
        let hidden = ports.count - min(ports.count, max(1, limit))
        return hidden > 0 ? shown + " +" + String(hidden) : shown
    }

    static func areInIncreasingOrder(_ lhs: ProcessEntry, _ rhs: ProcessEntry, sort: ProcessSort) -> Bool {
        areInIncreasingOrder(
            ProcessRow(entry: lhs, isInTerminal: false), ProcessRow(entry: rhs, isInTerminal: false), sort: sort)
    }

    static func areInIncreasingOrder(_ lhs: ProcessRow, _ rhs: ProcessRow, sort: ProcessSort) -> Bool {
        isOrdered(SortValues(lhs), SortValues(rhs), sort: sort, tieBreak: lhs.entry.pid < rhs.entry.pid)
    }

    private static func candidates(
        _ entries: [ProcessEntry], ports: [Int32: [UInt16]], terminalPIDs: Set<Int32>, onlyTerminals: Bool
    ) -> [ProcessRow] {
        entries
            .filter { !onlyTerminals || terminalPIDs.contains($0.pid) }
            .map {
                ProcessRow(
                    entry: $0, isInTerminal: terminalPIDs.contains($0.pid), ports: ports[$0.pid] ?? [],
                    bundle: AppBundle.containing(executable: $0.path))
            }
    }

    private static func normalized(_ filter: String) -> String {
        filter.trimmingCharacters(in: .whitespaces)
    }

    private static func matches(_ text: String, query: String) -> Bool {
        query.isEmpty || text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func isOrdered(_ lhs: SortValues, _ rhs: SortValues, sort: ProcessSort, tieBreak: Bool) -> Bool {
        if sort.key == .ports, lhs.ports.isEmpty != rhs.ports.isEmpty { return !lhs.ports.isEmpty }
        let order: ComparisonResult =
            switch sort.key {
            case .name: lhs.name.localizedStandardCompare(rhs.name)
            case .cpu: compare(lhs.cpu, rhs.cpu)
            case .memory: compare(lhs.memory, rhs.memory)
            case .pid: compare(lhs.pid, rhs.pid)
            case .ports: compare(lhs.ports.first ?? 0, rhs.ports.first ?? 0)
            }
        switch order {
        case .orderedAscending: return sort.ascending
        case .orderedDescending: return !sort.ascending
        case .orderedSame: return tieBreak
        }
    }

    private static func compare<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        lhs < rhs ? .orderedAscending : lhs > rhs ? .orderedDescending : .orderedSame
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
