import Foundation
import IOKit.ps

public struct BatteryStatus: Equatable, Sendable {
    public let percent: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let minutesRemaining: Int?

    public init(percent: Int, isCharging: Bool, isPluggedIn: Bool, minutesRemaining: Int?) {
        self.percent = percent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.minutesRemaining = minutesRemaining
    }
}

public enum BatteryProbe {
    public static func status() -> BatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let battery = status(from: description)
            else { continue }
            return battery
        }
        return nil
    }

    static func status(from description: [String: Any]) -> BatteryStatus? {
        guard let current = description[kIOPSCurrentCapacityKey] as? Int,
            let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { return nil }
        let percent = min(100, max(0, Int((Double(current) * 100 / Double(maximum)).rounded())))
        let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        let isPluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutesKey = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
        let minutes =
            (isPluggedIn && !isCharging) ? nil : (description[minutesKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        return BatteryStatus(
            percent: percent, isCharging: isCharging, isPluggedIn: isPluggedIn, minutesRemaining: minutes)
    }
}
