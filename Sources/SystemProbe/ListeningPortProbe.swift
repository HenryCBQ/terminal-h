import Darwin

public enum ListeningPortProbe {
    private static let fileDescriptorStride = MemoryLayout<proc_fdinfo>.stride
    private static let spareDescriptors = 16

    public static func listeningPorts(of pids: [Int32]) -> [Int32: [UInt16]] {
        var result: [Int32: [UInt16]] = [:]
        for pid in pids {
            let ports = listeningPorts(of: pid)
            if !ports.isEmpty { result[pid] = ports }
        }
        return result
    }

    public static func listeningPorts(of pid: Int32) -> [UInt16] {
        guard pid > 0 else { return [] }
        var ports = Set<UInt16>()
        for descriptor in socketDescriptors(of: pid) {
            if let port = listeningTCPPort(pid: pid, descriptor: descriptor) { ports.insert(port) }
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

    private static func listeningTCPPort(pid: Int32, descriptor: Int32) -> UInt16? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size) == size,
            info.psi.soi_kind == SOCKINFO_TCP,
            info.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
        else { return nil }
        let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport))
        return port == 0 ? nil : port
    }
}
