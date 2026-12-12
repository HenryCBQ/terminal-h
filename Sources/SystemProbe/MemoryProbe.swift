import Darwin

public enum MemoryPressure: Equatable, Sendable {
    case normal, warning, critical
}

public struct MemoryStatus: Equatable, Sendable {
    public let total: UInt64
    public let used: UInt64
    public let app: UInt64
    public let wired: UInt64
    public let compressed: UInt64
    public let cached: UInt64
    public let swapUsed: UInt64
    public let pressure: MemoryPressure

    public init(
        total: UInt64, used: UInt64, app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64,
        swapUsed: UInt64, pressure: MemoryPressure
    ) {
        self.total = total
        self.used = used
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public enum MemoryProbe {
    private enum PressureLevel {
        static let warning: Int32 = 2
        static let critical: Int32 = 4
    }

    public static func status() -> MemoryStatus? {
        guard let total = Sysctl.value("hw.memsize", as: UInt64.self), let stats = virtualMemoryStatistics()
        else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let cached = (UInt64(stats.external_page_count) + purgeable) * page
        let swap = Sysctl.value("vm.swapusage", as: xsw_usage.self)
        return MemoryStatus(
            total: total, used: min(total, app + wired + compressed), app: app, wired: wired,
            compressed: compressed, cached: cached, swapUsed: swap.map { UInt64($0.xsu_used) } ?? 0,
            pressure: pressure())
    }

    private static func virtualMemoryStatistics() -> vm_statistics64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? stats : nil
    }

    private static func pressure() -> MemoryPressure {
        switch Sysctl.value("kern.memorystatus_vm_pressure_level", as: Int32.self) {
        case PressureLevel.critical: return .critical
        case PressureLevel.warning: return .warning
        default: return .normal
        }
    }
}
