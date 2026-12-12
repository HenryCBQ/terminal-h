import Darwin

public struct NetworkRates: Equatable, Sendable {
    public let receivedPerSecond: Double
    public let sentPerSecond: Double
    public let totalReceived: UInt64
    public let totalSent: UInt64

    public init(receivedPerSecond: Double, sentPerSecond: Double, totalReceived: UInt64, totalSent: UInt64) {
        self.receivedPerSecond = receivedPerSecond
        self.sentPerSecond = sentPerSecond
        self.totalReceived = totalReceived
        self.totalSent = totalSent
    }
}

public final class NetworkSampler {
    private struct Counters {
        let received: UInt64
        let sent: UInt64
        let nanoseconds: UInt64
    }

    private var previous: Counters?

    public init() {}

    public func sample() -> NetworkRates? {
        guard let totals = Self.readTotals() else { return nil }
        let current = Counters(
            received: totals.received, sent: totals.sent, nanoseconds: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        defer { previous = current }
        guard let previous, current.nanoseconds > previous.nanoseconds else { return nil }
        let seconds = Double(current.nanoseconds - previous.nanoseconds) / Double(NSEC_PER_SEC)
        return NetworkRates(
            receivedPerSecond: Self.delta(current.received, previous.received) / seconds,
            sentPerSecond: Self.delta(current.sent, previous.sent) / seconds,
            totalReceived: current.received, totalSent: current.sent)
    }

    private static func delta(_ now: UInt64, _ before: UInt64) -> Double {
        now >= before ? Double(now - before) : 0
    }

    private static func readTotals() -> (received: UInt64, sent: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw in
            var received: UInt64 = 0
            var sent: UInt64 = 0
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr>.size
            while offset + headerSize <= size {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let length = Int(header.ifm_msglen)
                guard length > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= size {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if message.ifm_flags & IFF_LOOPBACK == 0 {
                        received &+= message.ifm_data.ifi_ibytes
                        sent &+= message.ifm_data.ifi_obytes
                    }
                }
                offset += length
            }
            return (received, sent)
        }
    }
}
