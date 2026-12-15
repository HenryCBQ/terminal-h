import Foundation
import SystemProbe
import TerminalCore

enum ProcessSortKey: String, CaseIterable {
    case name, network, cpu, memory, pid

    var defaultAscending: Bool {
        switch self {
        case .name, .pid: true
        case .cpu, .memory, .network: false
        }
    }
}

struct ProcessSort: Equatable {
    private static let separator: Character = ":"
    private static let ascendingMark = "asc"
    private static let descendingMark = "desc"

    var key: ProcessSortKey
    var ascending: Bool

    static let standard = ProcessSort(key: .name, ascending: true)

    init(key: ProcessSortKey, ascending: Bool) {
        self.key = key
        self.ascending = ascending
    }

    init?(storageValue: String) {
        let parts = storageValue.split(separator: Self.separator)
        guard parts.count == 2, let key = ProcessSortKey(rawValue: String(parts[0])),
            parts[1] == Self.ascendingMark || parts[1] == Self.descendingMark
        else { return nil }
        self.init(key: key, ascending: parts[1] == Self.ascendingMark)
    }

    var storageValue: String {
        key.rawValue + String(Self.separator) + (ascending ? Self.ascendingMark : Self.descendingMark)
    }
}

struct ProcessFilter: Equatable {
    var text = ""
    var onlyTerminals = false
    var onlyListening = false
}

struct ProcessRow: Equatable {
    let entry: ProcessEntry
    let isInTerminal: Bool
    var ports: [NetworkPort] = []
    var traffic: Double = 0
    var bundle: AppBundle?

    var isAppMain: Bool { bundle?.isMainExecutable(entry.path) ?? false }
}

struct ProcessGroup: Equatable {
    let bundle: AppBundle
    let members: [ProcessRow]
    let children: [ProcessRow]

    var cpu: Double { members.reduce(0) { $0 + $1.entry.cpu } }
    var memory: UInt64 { members.reduce(0) { $0 + $1.entry.memory } }
    var ports: [NetworkPort] { Set(members.flatMap(\.ports)).sorted() }
    var traffic: Double { members.reduce(0) { $0 + $1.traffic } }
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
        let traffic: Double
        let isApp: Bool

        init(_ row: ProcessRow) {
            name = row.entry.name
            cpu = row.entry.cpu
            memory = row.entry.memory
            pid = row.entry.pid
            traffic = row.traffic
            isApp = row.bundle != nil
        }

        init(_ group: ProcessGroup) {
            name = group.bundle.name
            cpu = group.cpu
            memory = group.memory
            pid = group.mainPIDs.first ?? group.members.map(\.entry.pid).min() ?? 0
            traffic = group.traffic
            isApp = true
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
    private static let nameLocale = Locale(identifier: "es")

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

    static func nodes(
        _ entries: [ProcessEntry], ports: [Int32: [NetworkPort]] = [:], traffic: [Int32: Double] = [:],
        terminalPIDs: Set<Int32>, filter: ProcessFilter = ProcessFilter(), sort: ProcessSort = .standard,
        bundles: AppBundleCache = AppBundleCache()
    ) -> [ProcessNode] {
        let query = normalized(filter.text)
        let all = candidates(
            entries, ports: ports, traffic: traffic, terminalPIDs: terminalPIDs, onlyTerminals: filter.onlyTerminals,
            bundles: bundles)
        bundles.forgetUnused()
        let byBundle = Dictionary(grouping: all.filter { $0.bundle != nil }) { $0.bundle?.path ?? "" }
        let isListed: (ProcessRow) -> Bool = { !filter.onlyListening || !$0.ports.isEmpty }
        var nodes: [ProcessNode] = []
        for row in all {
            guard let bundle = row.bundle, let members = byBundle[bundle.path], members.count >= minimumGroupSize
            else {
                if isListed(row), matches(row, query: query) { nodes.append(.process(row)) }
                continue
            }
            guard members.first?.entry.pid == row.entry.pid else { continue }
            let named = matches(bundle.name, query: query)
            let children = members.filter { isListed($0) && (named || matches($0, query: query)) }
            guard !children.isEmpty else { continue }
            let sortedChildren = sorted(children, sort: sort)
            nodes.append(.group(ProcessGroup(bundle: bundle, members: members, children: sortedChildren)))
        }
        return nodes.map { (node: $0, values: SortValues($0)) }
            .sorted { lhs, rhs in
                if lhs.values.isApp != rhs.values.isApp { return lhs.values.isApp }
                let tieBreak =
                    lhs.values.pid == rhs.values.pid ? lhs.node.id < rhs.node.id : lhs.values.pid < rhs.values.pid
                return isOrdered(lhs.values, rhs.values, sort: sort, tieBreak: tieBreak)
            }
            .map(\.node)
    }

    static func sorted(_ rows: [ProcessRow], sort: ProcessSort) -> [ProcessRow] {
        rows.map { (row: $0, values: SortValues($0)) }
            .sorted { isOrdered($0.values, $1.values, sort: sort, tieBreak: $0.row.entry.pid < $1.row.entry.pid) }
            .map(\.row)
    }

    static func changedColumns(from old: ProcessNode, to new: ProcessNode) -> Set<ProcessSortKey> {
        guard old != new else { return [] }
        return Set(ProcessSortKey.allCases.filter { DisplayedValues(old, key: $0) != DisplayedValues(new, key: $0) })
    }

    static func matches(_ row: ProcessRow, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if matches(row.entry.name, query: query) { return true }
        if String(row.entry.pid).hasPrefix(query) { return true }
        let port = query.hasPrefix(":") ? String(query.dropFirst()) : query
        guard !port.isEmpty, port.allSatisfy(\.isASCIIDigit) else { return false }
        return row.ports.contains { String($0.number).hasPrefix(port) }
    }

    static func portList(_ ports: [NetworkPort], limit: Int = visiblePortLimit) -> String {
        guard !ports.isEmpty else { return "" }
        let ordered = ports.filter { $0.transport == .tcp } + ports.filter { $0.transport == .udp }
        let shown = ordered.prefix(max(1, limit)).map(\.description).joined(separator: ", ")
        let hidden = ports.count - min(ports.count, max(1, limit))
        return hidden > 0 ? shown + " +" + String(hidden) : shown
    }

    static let minimumShownTraffic = 1.0

    static func trafficText(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= minimumShownTraffic else { return "" }
        return ByteFormat.rate(bytesPerSecond)
    }

    private static func candidates(
        _ entries: [ProcessEntry], ports: [Int32: [NetworkPort]], traffic: [Int32: Double], terminalPIDs: Set<Int32>,
        onlyTerminals: Bool, bundles: AppBundleCache
    ) -> [ProcessRow] {
        entries
            .filter { !onlyTerminals || terminalPIDs.contains($0.pid) }
            .map {
                ProcessRow(
                    entry: $0, isInTerminal: terminalPIDs.contains($0.pid), ports: ports[$0.pid] ?? [],
                    traffic: traffic[$0.pid] ?? 0, bundle: bundles.bundle(containing: $0.path))
            }
    }

    private static func normalized(_ filter: String) -> String {
        filter.trimmingCharacters(in: .whitespaces)
    }

    private static func matches(_ text: String, query: String) -> Bool {
        query.isEmpty || text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func isOrdered(_ lhs: SortValues, _ rhs: SortValues, sort: ProcessSort, tieBreak: Bool) -> Bool {
        let order: ComparisonResult =
            switch sort.key {
            case .name: compareNames(lhs.name, rhs.name)
            case .cpu: compare(lhs.cpu, rhs.cpu)
            case .memory: compare(lhs.memory, rhs.memory)
            case .pid: compare(lhs.pid, rhs.pid)
            case .network: compare(lhs.traffic, rhs.traffic)
            }
        switch order {
        case .orderedAscending: return sort.ascending
        case .orderedDescending: return !sort.ascending
        case .orderedSame: return tieBreak
        }
    }

    private static func compareNames(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .numeric]
        let order = lhs.compare(rhs, options: options, range: nil, locale: nameLocale)
        return order == .orderedSame ? lhs.compare(rhs) : order
    }

    private static func compare<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        lhs < rhs ? .orderedAscending : lhs > rhs ? .orderedDescending : .orderedSame
    }
}

private enum DisplayedValues: Equatable {
    case name(String, path: String, ports: [NetworkPort], isInTerminal: Bool, members: Int, isGroup: Bool)
    case text(String, level: UsageLevel)
    case traffic(Double)
    case pids([Int32])

    init(_ node: ProcessNode, key: ProcessSortKey) {
        switch (node, key) {
        case (.group(let group), .name):
            self = .name(
                group.bundle.name, path: group.bundle.path, ports: group.ports, isInTerminal: group.isInTerminal,
                members: group.members.count, isGroup: true)
        case (.process(let row), .name):
            self = .name(
                row.entry.name, path: row.entry.path, ports: row.ports, isInTerminal: row.isInTerminal, members: 1,
                isGroup: false)
        case (.group(let group), .network): self = .traffic(group.traffic)
        case (.process(let row), .network): self = .traffic(row.traffic)
        case (.group(let group), .cpu):
            self = .text(SystemFormat.cpuPercent(group.cpu), level: UsageLevel.cpu(group.cpu))
        case (.process(let row), .cpu):
            self = .text(
                row.entry.isMeasured ? SystemFormat.cpuPercent(row.entry.cpu) : "", level: UsageLevel.cpu(row.entry.cpu)
            )
        case (.group(let group), .memory):
            self = .text(ByteFormat.string(group.memory), level: UsageLevel.memory(group.memory))
        case (.process(let row), .memory):
            self = .text(
                row.entry.isMeasured ? ByteFormat.string(row.entry.memory) : "",
                level: UsageLevel.memory(row.entry.memory))
        case (.group(let group), .pid): self = .pids(group.mainPIDs)
        case (.process(let row), .pid): self = .pids([row.entry.pid])
        }
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
