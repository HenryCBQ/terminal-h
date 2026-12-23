import AppKit
import SystemProbe
import TerminalCore

@MainActor
final class ProcessCellRenderer {
    private static let inlinePortLimit = 1

    let icons = AppIconCache(size: PanelStyle.iconSize)
    var palette: ThemePalette
    var traffic: [Int32: ProcessTraffic] = [:]

    init(palette: ThemePalette) {
        self.palette = palette
    }

    func fill(_ cell: ProcessCellView, with node: ProcessNode, key: ProcessSortKey, isChild: Bool) {
        let previousToolTip = cell.toolTip
        cell.tone = .normal
        var toolTip: String?
        switch node {
        case .group(let group): toolTip = fill(cell, group: group, key: key)
        case .process(let row): toolTip = fill(cell, row: row, key: key, isChild: isChild)
        }
        if toolTip != previousToolTip { cell.toolTip = toolTip }
        cell.apply(palette: palette)
    }

    private func fill(_ cell: ProcessCellView, group: ProcessGroup, key: ProcessSortKey) -> String? {
        switch key {
        case .name:
            cell.label.stringValue = group.bundle.name
            cell.usesEmphasis = true
            cell.showsDot = group.isInTerminal
            cell.show(
                icon: icons.icon(for: group.bundle),
                ports: ProcessListModel.portList(group.ports, limit: Self.inlinePortLimit),
                detail: String(group.members.count))
            return [ProcessesPanelCopy.groupToolTip(group), portsLine(group.ports)].compactMap { $0 }.joined(
                separator: "\n")
        case .network:
            return fillTraffic(cell, total: group.traffic, pids: group.members.map(\.entry.pid))
        case .cpu:
            cell.label.stringValue = SystemFormat.cpuPercent(group.cpu)
            cell.tone = UsageLevel.cpu(group.cpu)
        case .memory:
            cell.label.stringValue = ByteFormat.string(group.memory)
            cell.tone = UsageLevel.memory(group.memory)
        case .pid: cell.label.stringValue = group.mainPIDs.count == 1 ? String(group.mainPIDs[0]) : ""
        }
        return nil
    }

    private func fill(_ cell: ProcessCellView, row: ProcessRow, key: ProcessSortKey, isChild: Bool) -> String? {
        switch key {
        case .name:
            cell.label.stringValue = row.entry.name
            cell.usesEmphasis = false
            cell.showsDot = row.isInTerminal
            cell.show(
                icon: isChild ? nil : row.bundle.map { icons.icon(for: $0) },
                ports: ProcessListModel.portList(row.ports, limit: Self.inlinePortLimit), detail: "")
            let origin =
                row.isInTerminal ? ProcessesPanelCopy.terminalTooltip : row.entry.path.isEmpty ? nil : row.entry.path
            let lines = [origin, portsLine(row.ports)].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .network:
            return fillTraffic(cell, total: row.traffic, pids: [row.entry.pid])
        case .cpu:
            cell.label.stringValue =
                row.entry.isMeasured ? SystemFormat.cpuPercent(row.entry.cpu) : ProcessesPanelCopy.unknown
            cell.tone = UsageLevel.cpu(row.entry.cpu)
            return row.entry.isMeasured ? nil : ProcessesPanelCopy.unknownToolTip
        case .memory:
            cell.label.stringValue =
                row.entry.isMeasured ? ByteFormat.string(row.entry.memory) : ProcessesPanelCopy.unknown
            cell.tone = UsageLevel.memory(row.entry.memory)
            return row.entry.isMeasured ? nil : ProcessesPanelCopy.unknownToolTip
        case .pid: cell.label.stringValue = String(row.entry.pid)
        }
        return nil
    }

    private func portsLine(_ ports: [NetworkPort]) -> String? {
        ports.isEmpty ? nil : ProcessesPanelCopy.portsToolTip(ports)
    }

    private func fillTraffic(_ cell: ProcessCellView, total: Double, pids: [Int32]) -> String? {
        cell.label.stringValue = ProcessListModel.trafficText(total)
        guard !cell.label.stringValue.isEmpty else { return nil }
        let parts = pids.compactMap { traffic[$0] }
        return ProcessesPanelCopy.trafficToolTip(
            received: parts.reduce(0) { $0 + $1.received }, sent: parts.reduce(0) { $0 + $1.sent })
    }
}
