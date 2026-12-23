import Darwin

public struct RunningProcess: Equatable, Sendable {
    public let pid: pid_t
    public let name: String

    public init(pid: pid_t, name: String) {
        self.pid = pid
        self.name = name
    }
}

public enum ProcessProbe {
    public static func name(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 4 + 1)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static func foregroundProcess(terminal descriptor: Int32, shell: pid_t) -> RunningProcess? {
        let group = tcgetpgrp(descriptor)
        guard group > 0, group != shell else { return nil }
        return runningProcess(inGroup: group)
    }

    static func runningProcess(inGroup group: pid_t) -> RunningProcess? {
        if let name = name(of: group) { return RunningProcess(pid: group, name: name) }
        return members(ofGroup: group).lazy
            .compactMap { pid in name(of: pid).map { RunningProcess(pid: pid, name: $0) } }.first
    }

    private static func members(ofGroup group: pid_t) -> [pid_t] {
        let type = UInt32(PROC_PGRP_ONLY)
        let stride = MemoryLayout<pid_t>.stride
        let needed = proc_listpids(type, UInt32(group), nil, 0)
        guard needed > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(needed) / stride)
        let written = proc_listpids(type, UInt32(group), &pids, Int32(pids.count * stride))
        guard written > 0 else { return [] }
        return pids.prefix(Int(written) / stride).filter { $0 > 0 }
    }

    public static func isAlive(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}
