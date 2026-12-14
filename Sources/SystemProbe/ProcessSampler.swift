import Darwin

public struct ProcessEntry: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let name: String
    public let user: String
    public let cpu: Double
    public let memory: UInt64
    public let threads: Int
    public let path: String
    public let uid: uid_t

    public init(
        pid: Int32, parentPID: Int32, name: String, user: String, cpu: Double, memory: UInt64, threads: Int,
        path: String = "", uid: uid_t = 0
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.name = name
        self.user = user
        self.cpu = cpu
        self.memory = memory
        self.threads = threads
        self.path = path
        self.uid = uid
    }
}

public final class ProcessSampler {
    private struct StartTime: Equatable {
        let seconds: UInt64
        let microseconds: UInt64
    }

    private struct CPUTime {
        let start: StartTime
        let nanoseconds: UInt64
    }

    private struct CachedName {
        let command: String
        let display: String
        let path: String
    }

    private static let spareSlots = 64

    private var previousTimes: [Int32: CPUTime] = [:]
    private var previousSampleNanoseconds: UInt64?
    private var userNames: [uid_t: String] = [:]
    private var cachedNames: [Int32: CachedName] = [:]
    private let ticksToNanoseconds: Double

    public init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        ticksToNanoseconds = timebase.denom == 0 ? 1 : Double(timebase.numer) / Double(timebase.denom)
    }

    public func sample() -> [ProcessEntry] {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let elapsed = previousSampleNanoseconds.map { now > $0 ? Double(now - $0) : 0 } ?? 0
        previousSampleNanoseconds = now
        var times: [Int32: CPUTime] = [:]
        var names: [Int32: CachedName] = [:]
        let entries = Self.allPIDs().compactMap { pid -> ProcessEntry? in
            guard let info = Self.shortInfo(pid) else { return nil }
            let command = CString.decode(tuple: info.pbsi_comm)
            let name = cachedName(pid, command: command)
            names[pid] = name
            let task = Self.taskInfo(pid)
            var cpu = 0.0
            if let task, let start = Self.startTime(pid) {
                let time = CPUTime(
                    start: start,
                    nanoseconds: UInt64(Double(task.pti_total_user + task.pti_total_system) * ticksToNanoseconds))
                times[pid] = time
                if let before = previousTimes[pid], before.start == time.start, elapsed > 0,
                    time.nanoseconds >= before.nanoseconds
                {
                    cpu = Double(time.nanoseconds - before.nanoseconds) / elapsed
                }
            }
            return ProcessEntry(
                pid: pid, parentPID: Int32(bitPattern: info.pbsi_ppid), name: name.display,
                user: userName(info.pbsi_uid), cpu: cpu, memory: task?.pti_resident_size ?? 0,
                threads: Int(task?.pti_threadnum ?? 0), path: name.path, uid: info.pbsi_uid)
        }
        previousTimes = times
        cachedNames = names
        return entries
    }

    private func cachedName(_ pid: Int32, command: String) -> CachedName {
        if let cached = cachedNames[pid], cached.command == command { return cached }
        let path = Self.executablePath(pid) ?? ""
        let display = Self.lastComponent(of: path) ?? command
        return CachedName(command: command, display: display.isEmpty ? String(pid) : display, path: path)
    }

    private static func allPIDs() -> [Int32] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(estimate) + spareSlots)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 >= 0 }
    }

    private static func shortInfo(_ pid: Int32) -> proc_bsdshortinfo? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func startTime(_ pid: Int32) -> StartTime? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return StartTime(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
    }

    private static func taskInfo(_ pid: Int32) -> proc_taskinfo? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size ? info : nil
    }

    private static func executablePath(_ pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = buffer.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0 else { return nil }
        let path = CString.decode(buffer.prefix(Int(length)))
        return path.isEmpty ? nil : path
    }

    private static func lastComponent(of path: String) -> String? {
        guard !path.isEmpty else { return nil }
        guard let slash = path.lastIndex(of: "/") else { return path.isEmpty ? nil : path }
        let name = String(path[path.index(after: slash)...])
        return name.isEmpty ? nil : name
    }

    private func userName(_ uid: uid_t) -> String {
        if let cached = userNames[uid] { return cached }
        var record = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 1024)
        let name: String
        if getpwuid_r(uid, &record, &buffer, buffer.count, &result) == 0, result != nil, let pointer = record.pw_name {
            name = String(cString: pointer)
        } else {
            name = String(uid)
        }
        userNames[uid] = name
        return name
    }
}

public struct ProcessIdentity: Equatable, Sendable {
    public let pid: Int32
    let startSeconds: UInt64
    let startMicroseconds: UInt64
}

public enum ProcessControl {
    public static func identity(of pid: Int32) -> ProcessIdentity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return ProcessIdentity(
            pid: pid, startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec)
    }

    public static func terminate(_ identity: ProcessIdentity, force: Bool) -> Bool {
        guard self.identity(of: identity.pid) == identity else { return false }
        return terminate(identity.pid, force: force)
    }

    public static func terminate(_ pid: Int32, force: Bool) -> Bool {
        guard pid > 1, pid != getpid() else { return false }
        return kill(pid, force ? SIGKILL : SIGTERM) == 0
    }
}
