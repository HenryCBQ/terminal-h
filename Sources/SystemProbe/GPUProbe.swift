import Foundation
import IOKit

public struct GPUStatus: Equatable, Sendable {
    public let name: String?
    public let coreCount: Int?
    public let utilization: Double
    public let rendererUtilization: Double?
    public let tilerUtilization: Double?
    public let memoryInUse: UInt64?
    public let memoryAllocated: UInt64?

    public init(
        name: String?, coreCount: Int?, utilization: Double, rendererUtilization: Double?, tilerUtilization: Double?,
        memoryInUse: UInt64?, memoryAllocated: UInt64?
    ) {
        self.name = name
        self.coreCount = coreCount
        self.utilization = utilization
        self.rendererUtilization = rendererUtilization
        self.tilerUtilization = tilerUtilization
        self.memoryInUse = memoryInUse
        self.memoryAllocated = memoryAllocated
    }
}

public enum GPUProbe {
    enum Key {
        static let statistics = "PerformanceStatistics"
        static let model = "model"
        static let coreCount = "gpu-core-count"
        static let device = "Device Utilization %"
        static let renderer = "Renderer Utilization %"
        static let tiler = "Tiler Utilization %"
        static let memoryInUse = "In use system memory"
        static let memoryAllocated = "Alloc system memory"
    }

    private static let serviceClass = "IOAccelerator"
    private static let percentScale = 100.0

    public static func status() -> GPUStatus? {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(serviceClass), &iterator)
                == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let statistics = property(service, Key.statistics) as? [String: Any] else { continue }
            let name = (property(service, Key.model) as? String).flatMap { $0.isEmpty ? nil : $0 }
            let cores = (property(service, Key.coreCount) as? NSNumber)?.intValue
            if let status = status(statistics: statistics, name: name, coreCount: cores) { return status }
        }
        return nil
    }

    static func status(statistics: [String: Any], name: String?, coreCount: Int?) -> GPUStatus? {
        guard let device = fraction(statistics[Key.device]) else { return nil }
        return GPUStatus(
            name: name, coreCount: coreCount.flatMap { $0 > 0 ? $0 : nil }, utilization: device,
            rendererUtilization: fraction(statistics[Key.renderer]), tilerUtilization: fraction(statistics[Key.tiler]),
            memoryInUse: bytes(statistics[Key.memoryInUse]), memoryAllocated: bytes(statistics[Key.memoryAllocated]))
    }

    private static func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func fraction(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let percent = number.doubleValue
        guard percent.isFinite else { return nil }
        return min(max(percent, 0), percentScale) / percentScale
    }

    private static func bytes(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber, number.int64Value > 0 else { return nil }
        return number.uint64Value
    }
}
