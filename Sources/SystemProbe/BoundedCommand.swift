import Darwin
import Foundation

enum BoundedCommand {
    enum Outcome: Equatable {
        case finished(status: Int32, output: Data)
        case timedOut(processGroup: pid_t)
        case failedToStart
    }

    private static let killGrace: TimeInterval = 1
    private static let pollInterval: useconds_t = 10_000
    private static let readChunk = 65_536

    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    static func run(_ executable: String, _ arguments: [String], environment: [String: String], until deadline: Date)
        -> Outcome
    {
        var pipeEnds: [Int32] = [-1, -1]
        guard pipe(&pipeEnds) == 0 else { return .failedToStart }
        let readEnd = pipeEnds[0]
        let writeEnd = pipeEnds[1]
        _ = fcntl(readEnd, F_SETFD, FD_CLOEXEC)
        _ = fcntl(writeEnd, F_SETFD, FD_CLOEXEC)
        guard let pid = spawn(executable, arguments, environment: environment, output: writeEnd, unused: readEnd) else {
            close(readEnd)
            close(writeEnd)
            return .failedToStart
        }
        close(writeEnd)
        let output = Output()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            drain(readEnd, into: output)
            close(readEnd)
            reading.leave()
        }
        let finishedReading = reading.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success
        guard finishedReading, let status = waitForExit(pid, until: deadline) else {
            kill(-pid, SIGKILL)
            _ = waitForExit(pid, until: Date().addingTimeInterval(killGrace))
            _ = reading.wait(timeout: .now() + killGrace)
            return .timedOut(processGroup: pid)
        }
        return .finished(status: status, output: output.value)
    }

    private static func spawn(
        _ executable: String, _ arguments: [String], environment: [String: String], output: Int32, unused: Int32
    ) -> pid_t? {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { return nil }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { return nil }
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addclose(&actions, unused)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)
        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        guard posix_spawn(&pid, executable, &actions, &attributes, argv, envp) == 0 else { return nil }
        return pid
    }

    private static func drain(_ descriptor: Int32, into output: Output) {
        var buffer = [UInt8](repeating: 0, count: readChunk)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, readChunk) }
            if count > 0 {
                output.append(Data(buffer.prefix(count)))
            } else if count < 0, errno == EINTR {
                continue
            } else {
                return
            }
        }
    }

    private static func waitForExit(_ pid: pid_t, until deadline: Date) -> Int32? {
        var status: Int32 = 0
        while true {
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid { return exitCode(status) }
            if result < 0, errno != EINTR { return nil }
            if Date() >= deadline { return nil }
            usleep(pollInterval)
        }
    }

    private static func exitCode(_ status: Int32) -> Int32 {
        status & 0x7F == 0 ? (status >> 8) & 0xFF : 128 + (status & 0x7F)
    }
}
