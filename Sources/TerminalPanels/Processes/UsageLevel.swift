import Foundation

enum UsageLevel: Equatable {
    case normal, elevated, high

    static let cpuElevated = 0.25
    static let cpuHigh = 0.70
    static let memoryElevated: UInt64 = 1_000_000_000
    static let memoryHigh: UInt64 = 4_000_000_000

    static func cpu(_ fraction: Double) -> UsageLevel {
        guard fraction.isFinite else { return .normal }
        if fraction >= cpuHigh { return .high }
        return fraction >= cpuElevated ? .elevated : .normal
    }

    static func memory(_ bytes: UInt64) -> UsageLevel {
        if bytes >= memoryHigh { return .high }
        return bytes >= memoryElevated ? .elevated : .normal
    }
}
