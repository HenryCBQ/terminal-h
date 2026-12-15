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
    public let isMeasured: Bool

    public init(
        pid: Int32, parentPID: Int32, name: String, user: String, cpu: Double, memory: UInt64, threads: Int,
        path: String = "", uid: uid_t = 0, isMeasured: Bool = true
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
        self.isMeasured = isMeasured
    }
}

public final class ProcessSampler {
    private struct StartTime: Hashable {
        let seconds: UInt64
        let microseconds: UInt64
    }

    private struct CPUTime {
        let start: StartTime
        let nanoseconds: UInt64
    }

    private struct NameKey: Hashable {
        let pid: Int32
        let start: StartTime?
        let command: String
    }

    private struct CachedName {
        let display: String
        let path: String
    }

    private struct Reading {
        let parentPID: Int32
        let uid: uid_t
        let command: String
        let start: StartTime?
        let task: proc_taskinfo?

        init(parentPID: Int32, uid: uid_t, command: String, start: StartTime?, task: proc_taskinfo?) {
            self.parentPID = parentPID
            self.uid = uid
            self.command = command
            self.start = start
            self.task = task
        }

        init(_ all: proc_taskallinfo) {
            self.init(
                parentPID: Int32(bitPattern: all.pbsd.pbi_ppid), uid: all.pbsd.pbi_uid,
                command: CString.decode(tuple: all.pbsd.pbi_comm),
                start: StartTime(seconds: all.pbsd.pbi_start_tvsec, microseconds: all.pbsd.pbi_start_tvusec),
                task: all.ptinfo)
        }
    }

    private static let spareSlots = 64

    private var previousTimes: [Int32: CPUTime] = [:]
    private var previousSampleNanoseconds: UInt64?
    private var userNames: [uid_t: String] = [:]
    private var cachedNames: [NameKey: CachedName] = [:]
    private var restricted: Set<Int32> = []
    private let ticksToNanoseconds: Double
    private let currentUser = getuid()

    public private(set) var lastInfoCallCount = 0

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
        var names: [NameKey: CachedName] = [:]
        var stillRestricted: Set<Int32> = []
        lastInfoCallCount = 0
        let entries = Self.allPIDs().compactMap { pid -> ProcessEntry? in
            guard let reading = read(pid) else { return nil }
            if reading.task == nil { stillRestricted.insert(pid) }
            let key = NameKey(pid: pid, start: reading.start, command: reading.command)
            let name = cachedNames[key] ?? Self.name(pid, command: reading.command)
            names[key] = name
            var cpu = 0.0
            if let task = reading.task, let start = reading.start {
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
                pid: pid, parentPID: reading.parentPID, name: name.display, user: userName(reading.uid), cpu: cpu,
                memory: reading.task?.pti_resident_size ?? 0, threads: Int(reading.task?.pti_threadnum ?? 0),
                path: name.path, uid: reading.uid, isMeasured: reading.task != nil)
        }
        previousTimes = times
        cachedNames = names
        restricted = stillRestricted
        return entries
    }

    private func read(_ pid: Int32) -> Reading? {
        if !restricted.contains(pid), let all = allInfo(pid) {
            return Reading(all)
        }
        guard let short = shortInfo(pid) else { return nil }
        if restricted.contains(pid), short.pbsi_uid == currentUser, let all = allInfo(pid) {
            return Reading(all)
        }
        return Reading(
            parentPID: Int32(bitPattern: short.pbsi_ppid), uid: short.pbsi_uid,
            command: CString.decode(tuple: short.pbsi_comm), start: nil, task: nil)
    }

    private static func name(_ pid: Int32, command: String) -> CachedName {
        let path = executablePath(pid) ?? ""
        let display = lastComponent(of: path) ?? command
        return CachedName(display: display.isEmpty ? String(pid) : display, path: path)
    }

    private static func allPIDs() -> [Int32] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(estimate) + spareSlots)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 >= 0 }
    }

    private func allInfo(_ pid: Int32) -> proc_taskallinfo? {
        lastInfoCallCount += 1
        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size ? info : nil
    }

    private func shortInfo(_ pid: Int32) -> proc_bsdshortinfo? {
        lastInfoCallCount += 1
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size ? info : nil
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
