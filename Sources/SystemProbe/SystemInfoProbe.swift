import Darwin
import Foundation
import IOKit

public enum CoreKind: Equatable, Sendable {
    case performance, efficiency
}

public struct SystemSummary: Equatable, Sendable {
    public let modelName: String
    public let productName: String?
    public let chipName: String?
    public let osVersion: String
    public let osBuild: String?
    public let hostName: String
    public let uptime: TimeInterval
    public let coreCount: Int
    public let performanceCoreCount: Int?
    public let efficiencyCoreCount: Int?
    public let coreKinds: [CoreKind]

    public init(
        modelName: String, productName: String?, chipName: String?, osVersion: String, osBuild: String?,
        hostName: String, uptime: TimeInterval, coreCount: Int, performanceCoreCount: Int?,
        efficiencyCoreCount: Int?, coreKinds: [CoreKind] = []
    ) {
        self.modelName = modelName
        self.productName = productName
        self.chipName = chipName
        self.osVersion = osVersion
        self.osBuild = osBuild
        self.hostName = hostName
        self.uptime = uptime
        self.coreCount = coreCount
        self.performanceCoreCount = performanceCoreCount
        self.efficiencyCoreCount = efficiencyCoreCount
        self.coreKinds = coreKinds
    }

    public var displayModelName: String { productName ?? modelName }
}

public enum SystemInfoProbe {
    private static let localDomainSuffix = ".local"
    private static let productEntryPath = "IODeviceTree:/product"
    private static let productNameKey = "product-name"
    private static let hybridLevelCount: Int32 = 2
    private static let cpusEntryPath = "IODeviceTree:/cpus"
    private static let clusterTypeKey = "cluster-type"
    private static let logicalIdentifierKey = "logical-cpu-id"
    private static let performanceCluster = "P"
    private static let efficiencyCluster = "E"

    public static func summary() -> SystemSummary {
        let info = ProcessInfo.processInfo
        let cores = coreLevels()
        return SystemSummary(
            modelName: Sysctl.string("hw.model") ?? "Mac", productName: productName(), chipName: chipName(),
            osVersion: osVersion(info), osBuild: nonEmpty(Sysctl.string("kern.osversion")), hostName: hostName(),
            uptime: uptime(fallback: info.systemUptime), coreCount: info.activeProcessorCount,
            performanceCoreCount: cores?.performance, efficiencyCoreCount: cores?.efficiency, coreKinds: coreKinds())
    }

    public static func productName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, productEntryPath)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        let value = property(entry, productNameKey)
        if let data = value as? Data { return nonEmpty(CString.decode(data)) }
        return nonEmpty(value as? String)
    }

    public static func chipName() -> String? {
        nonEmpty(Sysctl.string("machdep.cpu.brand_string")?.trimmingCharacters(in: .whitespaces))
    }

    static func coreLevels() -> (performance: Int, efficiency: Int)? {
        guard Sysctl.value("hw.nperflevels", as: Int32.self) == hybridLevelCount,
            let performance = Sysctl.value("hw.perflevel0.logicalcpu", as: Int32.self),
            let efficiency = Sysctl.value("hw.perflevel1.logicalcpu", as: Int32.self),
            performance > 0, efficiency > 0
        else { return nil }
        return (Int(performance), Int(efficiency))
    }

    public static func coreKinds() -> [CoreKind] {
        let parent = IORegistryEntryFromPath(kIOMainPortDefault, cpusEntryPath)
        guard parent != 0 else { return [] }
        defer { IOObjectRelease(parent) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(parent, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var cores: [(identifier: Int, kind: CoreKind)] = []
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            guard let identifier = (property(child, logicalIdentifierKey) as? NSNumber)?.intValue,
                let kind = coreKind(property(child, clusterTypeKey))
            else { return [] }
            cores.append((identifier, kind))
        }
        return cores.sorted { $0.identifier < $1.identifier }.map(\.kind)
    }

    private static func coreKind(_ value: Any?) -> CoreKind? {
        let text = (value as? Data).map { CString.decode($0) } ?? value as? String
        switch text {
        case performanceCluster: return .performance
        case efficiencyCluster: return .efficiency
        default: return nil
        }
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func osVersion(_ info: ProcessInfo) -> String {
        let version = info.operatingSystemVersion
        return version.patchVersion == 0
            ? "\(version.majorVersion).\(version.minorVersion)"
            : "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func hostName() -> String {
        var buffer = [UInt8](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        let name = buffer.withUnsafeMutableBufferPointer { pointer -> String in
            guard let base = pointer.baseAddress,
                gethostname(UnsafeMutableRawPointer(base).assumingMemoryBound(to: CChar.self), pointer.count - 1) == 0
            else { return "" }
            return CString.decode(pointer)
        }
        return name.hasSuffix(localDomainSuffix) ? String(name.dropLast(localDomainSuffix.count)) : name
    }

    private static func uptime(fallback: TimeInterval) -> TimeInterval {
        guard let boot = Sysctl.value("kern.boottime", as: timeval.self) else { return fallback }
        let booted = Double(boot.tv_sec) + Double(boot.tv_usec) / Double(USEC_PER_SEC)
        let elapsed = Date().timeIntervalSince1970 - booted
        return elapsed > 0 ? elapsed : fallback
    }
}
