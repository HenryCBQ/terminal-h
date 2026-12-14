import Darwin

public struct NetworkPort: Hashable, Comparable, Sendable, CustomStringConvertible, ExpressibleByIntegerLiteral {
    public enum Transport: Int, Comparable, Sendable {
        case tcp
        case udp

        public static func < (lhs: Transport, rhs: Transport) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let number: UInt16
    public let transport: Transport

    public init(_ number: UInt16, _ transport: Transport = .tcp) {
        self.number = number
        self.transport = transport
    }

    public init(integerLiteral value: UInt16) {
        self.init(value)
    }

    public var description: String {
        transport == .udp ? ":\(number)/udp" : ":\(number)"
    }

    public static func < (lhs: NetworkPort, rhs: NetworkPort) -> Bool {
        (lhs.number, lhs.transport) < (rhs.number, rhs.transport)
    }
}

public enum ListeningPortProbe {
    private static let fileDescriptorStride = MemoryLayout<proc_fdinfo>.stride
    private static let spareDescriptors = 16

    public static func listeningPorts(of pids: [Int32]) -> [Int32: [NetworkPort]] {
        var result: [Int32: [NetworkPort]] = [:]
        for pid in pids {
            let ports = listeningPorts(of: pid)
            if !ports.isEmpty { result[pid] = ports }
        }
        return result
    }

    public static func listeningPorts(of pid: Int32) -> [NetworkPort] {
        guard pid > 0 else { return [] }
        var ports = Set<NetworkPort>()
        for descriptor in socketDescriptors(of: pid) {
            if let port = listeningPort(pid: pid, descriptor: descriptor) { ports.insert(port) }
        }
        return ports.sorted()
    }

    private static func socketDescriptors(of pid: Int32) -> [Int32] {
        let estimate = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard estimate > 0 else { return [] }
        let capacity = Int(estimate) / fileDescriptorStride + spareDescriptors
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let filled = descriptors.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard filled > 0 else { return [] }
        return descriptors.prefix(Int(filled) / fileDescriptorStride)
            .filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) }
            .map(\.proc_fd)
    }

    private static func listeningPort(pid: Int32, descriptor: Int32) -> NetworkPort? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size) == size else { return nil }
        let socket = info.psi
        if socket.soi_kind == SOCKINFO_TCP {
            guard socket.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN else { return nil }
            return port(socket.soi_proto.pri_tcp.tcpsi_ini.insi_lport, .tcp)
        }
        guard socket.soi_kind == SOCKINFO_IN, socket.soi_protocol == IPPROTO_UDP,
            socket.soi_proto.pri_in.insi_fport == 0
        else { return nil }
        return port(socket.soi_proto.pri_in.insi_lport, .udp)
    }

    private static func port(_ raw: Int32, _ transport: NetworkPort.Transport) -> NetworkPort? {
        let number = UInt16(bigEndian: UInt16(truncatingIfNeeded: raw))
        return number == 0 ? nil : NetworkPort(number, transport)
    }
}
