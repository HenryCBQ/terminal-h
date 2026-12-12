import Foundation

public enum ByteFormat {
    private static let base = 1000.0
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    private static let decimalThreshold = 100.0
    private static let rateSuffix = "/s"

    public static func string(_ bytes: UInt64) -> String {
        var value = Double(bytes)
        var unit = 0
        while value >= base, unit < units.count - 1 {
            value /= base
            unit += 1
        }
        guard unit > 0 else { return "\(bytes) \(units[0])" }
        if value < decimalThreshold, (value * 10).rounded() / 10 < decimalThreshold {
            return "\(decimal(value)) \(units[unit])"
        }
        let rounded = value.rounded()
        if rounded >= base, unit < units.count - 1 {
            return "\(decimal(rounded / base)) \(units[unit + 1])"
        }
        return "\(Int(rounded)) \(units[unit])"
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        let clamped = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
        return string(UInt64(clamped.rounded())) + rateSuffix
    }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}
