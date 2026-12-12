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
        guard group > 0, group != shell, let name = name(of: group) else { return nil }
        return RunningProcess(pid: group, name: name)
    }

    public static func isAlive(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}
