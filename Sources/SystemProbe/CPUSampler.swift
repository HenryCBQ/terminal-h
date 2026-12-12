import Darwin

public struct CPUUsage: Equatable, Sendable {
    public let total: Double
    public let perCore: [Double]

    public init(total: Double, perCore: [Double]) {
        self.total = total
        self.perCore = perCore
    }
}

public final class CPUSampler {
    private struct CoreTicks {
        let busy: UInt32
        let idle: UInt32
    }

    private var previous: [CoreTicks] = []

    public init() {}

    public func sample() -> CPUUsage? {
        guard let current = Self.readTicks() else { return nil }
        let baseline =
            previous.count == current.count ? previous : current.map { _ in CoreTicks(busy: 0, idle: 0) }
        previous = current
        var busyTotal: UInt64 = 0
        var allTotal: UInt64 = 0
        let perCore = zip(current, baseline).map { now, before -> Double in
            let busy = UInt64(now.busy &- before.busy)
            let all = busy + UInt64(now.idle &- before.idle)
            busyTotal += busy
            allTotal += all
            return all == 0 ? 0 : Double(busy) / Double(all)
        }
        let total = allTotal == 0 ? 0 : Double(busyTotal) / Double(allTotal)
        return CPUUsage(total: total, perCore: perCore)
    }

    private static func readTicks() -> [CoreTicks]? {
        var processorCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &processorCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(processorCount)).map { core in
            let base = core * stride
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            return CoreTicks(busy: user &+ system &+ nice, idle: idle)
        }
    }
}
