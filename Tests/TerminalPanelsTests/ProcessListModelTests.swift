import Foundation
import Testing

@testable import SystemProbe
import TerminalCore
@testable import TerminalPanels

struct ProcessListModelTests {
    private static let claude = "/Applications/Claude.app"

    private func process(
        _ pid: Int32, parent: Int32, _ name: String, cpu: Double = 0, memory: UInt64 = 0, path: String = ""
    ) -> ProcessEntry {
        ProcessEntry(
            pid: pid, parentPID: parent, name: name, user: "me", cpu: cpu, memory: memory, threads: 1, path: path)
    }

    private var appSample: [ProcessEntry] {
        [
            process(10, parent: 1, "Claude", cpu: 0.1, memory: 100, path: Self.claude + "/Contents/MacOS/Claude"),
            process(
                11, parent: 10, "Claude Helper (Renderer)", cpu: 0.4, memory: 400,
                path: Self.claude
                    + "/Contents/Frameworks/Claude Helper (Renderer).app/Contents/MacOS/Claude Helper (Renderer)"),
            process(
                12, parent: 10, "Claude Helper", cpu: 0.2, memory: 50,
                path: Self.claude + "/Contents/Frameworks/Claude Helper.app/Contents/MacOS/Claude Helper"),
            process(
                20, parent: 1, "Notes", cpu: 0.05, memory: 80,
                path: "/System/Applications/Notes.app/Contents/MacOS/Notes"),
            process(30, parent: 1, "node", cpu: 0.6, memory: 200, path: "/opt/homebrew/bin/node"),
            process(31, parent: 1, "postgres", cpu: 0, memory: 30, path: "/opt/homebrew/bin/postgres"),
        ]
    }

    private let appPorts: [Int32: [NetworkPort]] = [11: [8123], 30: [3000, 9229], 31: [5432]]

    private let appTraffic: [Int32: Double] = [11: 2000, 12: 500, 30: 10]

    private func nodes(
        _ text: String = "", onlyListening: Bool = false, sort: ProcessSort = .standard
    ) -> [ProcessNode] {
        ProcessListModel.nodes(
            appSample, ports: appPorts, traffic: appTraffic, terminalPIDs: [],
            filter: ProcessFilter(text: text, onlyListening: onlyListening), sort: sort)
    }

    private func pids(
        _ entries: [ProcessEntry], terminalPIDs: Set<Int32> = [], filter: ProcessFilter = ProcessFilter(),
        sort: ProcessSort = .standard
    ) -> [Int32] {
        ProcessListModel.nodes(entries, terminalPIDs: terminalPIDs, filter: filter, sort: sort).compactMap {
            guard case .process(let row) = $0 else { return nil }
            return row.entry.pid
        }
    }

    private func group(_ node: ProcessNode?) -> ProcessGroup? {
        guard case .group(let group) = node else { return nil }
        return group
    }

    private var sample: [ProcessEntry] {
        [
            process(1, parent: 0, "launchd", cpu: 0.01, memory: 10),
            process(100, parent: 1, "TerminalH", cpu: 0.2, memory: 300),
            process(200, parent: 100, "zsh", cpu: 0, memory: 5),
            process(201, parent: 200, "vim", cpu: 0.5, memory: 50),
            process(202, parent: 201, "rg", cpu: 0.9, memory: 20),
            process(300, parent: 100, "zsh", cpu: 0, memory: 5),
            process(400, parent: 1, "Música", cpu: 0.05, memory: 900),
        ]
    }

    @Test func marksDescendantsOfTerminalShells() {
        let marked = ProcessListModel.terminalProcesses(roots: [200], in: sample)
        #expect(marked == [200, 201, 202])
    }

    @Test func ignoresUnknownAndSystemRoots() {
        #expect(ProcessListModel.terminalProcesses(roots: [999, 1, 0], in: sample).isEmpty)
        #expect(ProcessListModel.terminalProcesses(roots: [], in: sample).isEmpty)
    }

    @Test func survivesParentCycles() {
        let cyclic = [process(10, parent: 11, "a"), process(11, parent: 10, "b")]
        #expect(ProcessListModel.terminalProcesses(roots: [10], in: cyclic) == [10, 11])
    }

    @Test func sortsAlphabeticallyByDefaultIgnoringCaseAndAccents() {
        #expect(ProcessSort.standard == ProcessSort(key: .name, ascending: true))
        #expect(pids(sample) == [1, 400, 202, 100, 201, 200, 300])
    }

    @Test func sortsByEveryKey() {
        #expect(pids(sample, sort: ProcessSort(key: .cpu, ascending: false)) == [202, 201, 100, 400, 1, 200, 300])
        #expect(pids(sample, sort: ProcessSort(key: .memory, ascending: false)).first == 400)
        #expect(pids(sample, sort: ProcessSort(key: .pid, ascending: false)).first == 400)
        #expect(pids(sample, sort: ProcessSort(key: .name, ascending: false)).prefix(2) == [200, 300])
    }

    @Test func filtersByNameIgnoringCaseAndAccentsOrByPID() {
        #expect(pids(sample, filter: ProcessFilter(text: "musica")) == [400])
        #expect(Set(pids(sample, filter: ProcessFilter(text: " 20"))) == [200, 201, 202])
    }

    @Test func showsOnlyTerminalProcessesWhenAsked() {
        let marked = ProcessListModel.terminalProcesses(roots: [200, 300], in: sample)
        let only = ProcessFilter(onlyTerminals: true)
        #expect(pids(sample, terminalPIDs: marked, filter: only) == [202, 201, 200, 300])
        let rows = ProcessListModel.nodes(sample, terminalPIDs: marked, filter: only)
        #expect(rows.allSatisfy { if case .process(let row) = $0 { row.isInTerminal } else { false } })
    }

    @Test func listsAppsFirstThenLooseProcessesAlphabetically() throws {
        let tree = nodes()
        #expect(tree.map(\.id) == ["app:/Applications/Claude.app", "pid:20", "pid:30", "pid:31"])
        let claude = try #require(group(tree.first))
        #expect(claude.children.map(\.entry.name) == ["Claude", "Claude Helper", "Claude Helper (Renderer)"])
    }

    @Test func orderIsStableWhenUsageChanges() {
        let before = nodes().map(\.id)
        let busier = appSample.map {
            ProcessEntry(
                pid: $0.pid, parentPID: $0.parentPID, name: $0.name, user: $0.user, cpu: Double($0.pid % 7),
                memory: UInt64($0.pid) * 1000, threads: 1, path: $0.path)
        }
        let after = ProcessListModel.nodes(busier, ports: appPorts, terminalPIDs: []).map(\.id)
        #expect(before == after)
    }

    @Test func groupsProcessesOfTheSameApp() throws {
        let claude = try #require(group(nodes().first))
        #expect(claude.bundle.name == "Claude")
        #expect(claude.members.count == 3)
        #expect(abs(claude.cpu - 0.7) < 0.0001)
        #expect(claude.memory == 550)
        #expect(claude.ports == [8123])
        #expect(claude.traffic == 2500)
        #expect(claude.mainPIDs == [10])
        #expect(claude.terminationPIDs == [10])
        guard case .process(let notes) = nodes()[1] else {
            Issue.record("Notes should stay a single row")
            return
        }
        #expect(notes.bundle?.name == "Notes")
    }

    @Test func sortsGroupsByTheirSumsKeepingAppsFirst() throws {
        let byCPU = nodes(sort: ProcessSort(key: .cpu, ascending: false))
        #expect(byCPU.map(\.id) == ["app:/Applications/Claude.app", "pid:20", "pid:30", "pid:31"])
        #expect(try #require(group(byCPU.first)).children.map(\.entry.pid) == [11, 12, 10])
        let byMemory = nodes(sort: ProcessSort(key: .memory, ascending: true))
        #expect(byMemory.map(\.id) == ["pid:20", "app:/Applications/Claude.app", "pid:31", "pid:30"])
        let byNetwork = nodes(sort: ProcessSort(key: .network, ascending: false))
        #expect(byNetwork.map(\.id) == ["app:/Applications/Claude.app", "pid:20", "pid:30", "pid:31"])
    }

    @Test func filterShowsAGroupWithOnlyItsMatchingChildren() throws {
        let tree = nodes("renderer")
        let claude = try #require(group(tree.first))
        #expect(tree.count == 1)
        #expect(claude.children.map(\.entry.pid) == [11])
        #expect(claude.members.count == 3)
    }

    @Test func filterOnTheAppNameShowsEveryChild() throws {
        let tree = nodes("claude")
        #expect(try #require(group(tree.first)).children.count == 3)
        #expect(tree.count == 1)
    }

    @Test func filterMatchesListeningPorts() {
        #expect(nodes("3000").map(\.id) == ["pid:30"])
        #expect(nodes(":5432").map(\.id) == ["pid:31"])
        #expect(group(nodes("8123").first)?.children.map(\.entry.pid) == [11])
        #expect(nodes("54").map(\.id) == ["pid:31"])
        #expect(nodes(":").isEmpty)
    }

    @Test func onlyListeningKeepsProcessesAndGroupsWithPorts() throws {
        let tree = nodes(onlyListening: true)
        #expect(tree.map(\.id) == ["app:/Applications/Claude.app", "pid:30", "pid:31"])
        let claude = try #require(group(tree.first))
        #expect(claude.children.map(\.entry.pid) == [11])
        #expect(claude.members.count == 3)
        #expect(nodes("claude", onlyListening: true).count == 1)
        #expect(nodes("notes", onlyListening: true).isEmpty)
    }

    @Test func terminalFilterAppliesBeforeGrouping() {
        let tree = ProcessListModel.nodes(
            appSample, ports: appPorts, terminalPIDs: [11, 30], filter: ProcessFilter(onlyTerminals: true))
        #expect(tree.map(\.id) == ["pid:11", "pid:30"])
        let all = ProcessListModel.nodes(appSample, ports: appPorts, terminalPIDs: [11])
        #expect(group(all.first)?.isInTerminal == true)
    }

    @Test func groupWithoutMainExecutableTerminatesEveryMember() {
        let helpers = appSample.filter { $0.pid == 11 || $0.pid == 12 }
        let tree = ProcessListModel.nodes(helpers, terminalPIDs: [])
        #expect(group(tree.first)?.mainPIDs == [])
        #expect(group(tree.first)?.terminationPIDs == [11, 12])
    }

    @Test func countsVisibleProcesses() {
        #expect(nodes().reduce(0) { $0 + $1.visibleProcessCount } == 6)
        #expect(nodes("renderer").reduce(0) { $0 + $1.visibleProcessCount } == 1)
    }

    @Test func formatsPortsCompactly() {
        #expect(ProcessListModel.portList([]) == "")
        #expect(ProcessListModel.portList([3000]) == ":3000")
        #expect(ProcessListModel.portList([3000, 5432]) == ":3000, :5432")
        #expect(ProcessListModel.portList([80, 443, 3000, 5432, 8080]) == ":80, :443, :3000 +2")
        #expect(ProcessListModel.portList([80, 443], limit: 1) == ":80 +1")
        #expect(ProcessListModel.portList([80], limit: 0) == ":80")
        #expect(ProcessListModel.portList([NetworkPort(53, .udp), 8080]) == ":8080, :53/udp")
        #expect(NetworkPort(5353, .udp).description == ":5353/udp")
    }

    @Test func formatsTrafficAndHidesIdleProcesses() {
        #expect(ProcessListModel.trafficText(0) == "")
        #expect(ProcessListModel.trafficText(0.4) == "")
        #expect(ProcessListModel.trafficText(.nan) == "")
        #expect(ProcessListModel.trafficText(12_000) == "12,0 KB/s")
        #expect(ProcessListModel.trafficText(500) == "500 B/s")
    }

    @Test func storesTheSortChoice() {
        for sort in [ProcessSort.standard, ProcessSort(key: .cpu, ascending: false)] {
            #expect(ProcessSort(storageValue: sort.storageValue) == sort)
        }
        #expect(ProcessSort(storageValue: "ports:asc") == nil)
        #expect(ProcessSort(storageValue: "cpu") == nil)
        #expect(ProcessSort(storageValue: "cpu:up") == nil)
    }

    @Test func persistsTheSortChoiceInAPrivateSuite() throws {
        let suite = "terminal-h.tests." + String(UInt64.random(in: 0...UInt64.max))
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ProcessSort(key: .memory, ascending: false).storageValue, forKey: "sort")
        let restored = defaults.string(forKey: "sort").flatMap(ProcessSort.init(storageValue:))
        #expect(restored == ProcessSort(key: .memory, ascending: false))
    }

    @Test func reusesBundleLookupsAcrossRefreshesAndForgetsGoneProcesses() {
        let bundles = AppBundleCache()
        let first = ProcessListModel.nodes(appSample, terminalPIDs: [], bundles: bundles)
        #expect(bundles.count == appSample.count)
        let second = ProcessListModel.nodes(appSample, terminalPIDs: [], bundles: bundles)
        #expect(first == second)
        _ = ProcessListModel.nodes(Array(appSample.prefix(2)), terminalPIDs: [], bundles: bundles)
        #expect(bundles.count == 2)
    }

    @Test func sortedRowsMatchPairwiseOrdering() {
        let rows = appSample.map { ProcessRow(entry: $0, isInTerminal: false) }
        let byCPU = ProcessListModel.sorted(rows, sort: ProcessSort(key: .cpu, ascending: false))
        #expect(byCPU.map(\.entry.pid) == [30, 11, 12, 10, 20, 31])
        let byName = ProcessListModel.sorted(rows, sort: .standard)
        #expect(byName.map(\.entry.name).first == "Claude")
    }

    @Test func changedColumnsListOnlyWhatTheRowShowsDifferently() {
        let entry = process(30, parent: 1, "node", cpu: 0.1, memory: 200, path: "/opt/homebrew/bin/node")
        let row = ProcessRow(entry: entry, isInTerminal: false)
        #expect(ProcessListModel.changedColumns(from: .process(row), to: .process(row)).isEmpty)
        let tinyCPUChange = ProcessRow(
            entry: process(30, parent: 1, "node", cpu: 0.10001, memory: 200, path: "/opt/homebrew/bin/node"),
            isInTerminal: false)
        #expect(ProcessListModel.changedColumns(from: .process(row), to: .process(tinyCPUChange)).isEmpty)
        let busier = ProcessRow(
            entry: process(30, parent: 1, "node", cpu: 0.5, memory: 200, path: "/opt/homebrew/bin/node"),
            isInTerminal: false, traffic: 2048)
        #expect(ProcessListModel.changedColumns(from: .process(row), to: .process(busier)) == [.cpu, .network])
        let listening = ProcessRow(entry: entry, isInTerminal: false, ports: [3000])
        #expect(ProcessListModel.changedColumns(from: .process(row), to: .process(listening)) == [.name])
    }
}
