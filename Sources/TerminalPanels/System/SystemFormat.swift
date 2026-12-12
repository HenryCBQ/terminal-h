import Foundation
import SystemProbe

enum SystemFormat {
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 86_400
    private static let gibibyte = 1_073_741_824.0
    private static let kibibyte = 1_024.0
    private static let memoryUnits = ["B", "KB", "MB", "GB", "TB"]
    private static let memoryDecimalThreshold = 100.0

    static func percent(_ fraction: Double) -> String {
        let value = fraction.isFinite ? max(0, fraction) : 0
        return "\(Int((value * 100).rounded())) %"
    }

    static func cpuPercent(_ fraction: Double) -> String {
        let value = fraction.isFinite ? max(0, fraction * 100) : 0
        return decimal(value, digits: 1)
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let total = seconds.isFinite ? max(0, seconds) : 0
        let days = Int(total / day)
        if days > 0 { return "hace " + counted(days, "día", "días") }
        let hours = Int(total / hour)
        if hours > 0 { return "hace " + counted(hours, "hora", "horas") }
        let minutes = Int(total / minute)
        if minutes > 0 { return "hace " + counted(minutes, "minuto", "minutos") }
        return "hace menos de un minuto"
    }

    static func coreCaption(total: Int, kinds: [CoreKind], performance: Int?, efficiency: Int?) -> String {
        let base = "Por núcleo"
        if kinds.count == total, kinds.contains(.performance), kinds.contains(.efficiency) {
            let groups = CoreGroups.runs(kinds).map { coreGroup($0.kind, $0.count) }
            return "\(base) · " + groups.joined(separator: " + ")
        }
        if let performance, let efficiency, performance > 0, efficiency > 0, performance + efficiency == total {
            return "\(base) · \(coreGroup(.performance, performance)) + \(coreGroup(.efficiency, efficiency))"
        }
        return total > 0 ? "\(base) · \(total)" : base
    }

    private static func coreGroup(_ kind: CoreKind, _ count: Int) -> String {
        switch kind {
        case .performance: counted(count, "rápido", "rápidos")
        case .efficiency: counted(count, "eficiente", "eficientes")
        }
    }

    static func gpuSubtitle(name: String?, cores: Int?) -> String {
        let coreText = cores.map { counted($0, "núcleo", "núcleos") }
        return [name, coreText].compactMap { $0 }.joined(separator: " · ")
    }

    static func memory(_ bytes: UInt64) -> String {
        var value = Double(bytes)
        var unit = 0
        while value >= kibibyte, unit < memoryUnits.count - 1 {
            value /= kibibyte
            unit += 1
        }
        guard unit > 0 else { return "\(bytes) \(memoryUnits[0])" }
        return value < memoryDecimalThreshold
            ? "\(decimal(value, digits: 1)) \(memoryUnits[unit])" : "\(Int(value.rounded())) \(memoryUnits[unit])"
    }

    static func installedMemory(_ bytes: UInt64) -> String {
        "\(Int((Double(bytes) / gibibyte).rounded())) GB"
    }

    static func counted(_ count: Int, _ singular: String, _ plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = seconds.isFinite ? max(0, seconds) : 0
        let days = Int(total / day)
        let hours = Int(total.truncatingRemainder(dividingBy: day) / hour)
        let minutes = Int(total.truncatingRemainder(dividingBy: hour) / minute)
        if days > 0 { return hours > 0 ? "\(days) d \(hours) h" : "\(days) d" }
        if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
        return minutes > 0 ? "\(minutes) min" : "menos de 1 min"
    }

    static func pressure(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: "normal"
        case .warning: "advertencia"
        case .critical: "crítica"
        }
    }

    static func free(_ available: UInt64) -> String {
        "\(ByteFormat.string(available)) libres"
    }

    static func freeSpace(available: UInt64, total: UInt64) -> String {
        "\(ByteFormat.string(available)) libres de \(ByteFormat.string(total))"
    }

    static func usage(used: UInt64, total: UInt64) -> String {
        "\(memory(used)) de \(memory(total))"
    }

    static func battery(_ status: BatteryStatus) -> String {
        let state =
            if status.isCharging {
                "cargando"
            } else if status.isPluggedIn {
                "conectada"
            } else {
                "con batería"
            }
        guard let minutes = status.minutesRemaining else { return state.capitalizedFirst }
        let remaining = duration(TimeInterval(minutes) * minute)
        let detail = status.isCharging ? "llena en \(remaining)" : "quedan \(remaining)"
        return "\(state.capitalizedFirst) · \(detail)"
    }

    static func decimal(_ value: Double, digits: Int) -> String {
        String(format: "%.\(digits)f", value.isFinite ? value : 0).replacingOccurrences(of: ".", with: ",")
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
