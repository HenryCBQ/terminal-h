import Darwin
import Foundation
import SystemProbe
import TerminalPty

final class PseudoTerminal {
    private static let readChunk = 65_536
    static let hangupGrace: TimeInterval = 2
    private static let reapPollInterval: useconds_t = 50_000

    let processID: pid_t
    let descriptor: Int32
    private let readSource: DispatchSourceRead
    private let writeSource: DispatchSourceWrite
    private let exitSource: DispatchSourceProcess
    private let buffer: UnsafeMutableRawPointer
    private let writeLock = NSLock()
    private static let compactionThreshold = 65_536
    private var pending: [UInt8] = []
    private var pendingStart = 0
    private var writing = false
    private var closed = false
    private var started = false
    private var reaped = false

    init?(
        launch: ShellLaunch, columns: UInt16, rows: UInt16, queue: DispatchQueue,
        onData: @escaping (UnsafeRawBufferPointer) -> Void, onExit: @escaping () -> Void
    ) {
        var master: Int32 = -1
        let environment = launch.environment.map { "\($0.key)=\($0.value)" }
        let pid = withCStrings(launch.arguments) { argv in
            withCStrings(environment) { envp in
                terminal_pty_spawn(launch.path, argv, envp, launch.workingDirectory, columns, rows, &master)
            }
        }
        guard pid > 0, master >= 0 else { return nil }
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK)

        processID = pid
        descriptor = master
        buffer = UnsafeMutableRawPointer.allocate(byteCount: Self.readChunk, alignment: 1)
        readSource = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        writeSource = DispatchSource.makeWriteSource(fileDescriptor: master, queue: queue)
        exitSource = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)

        let chunk = Self.readChunk
        readSource.setEventHandler { [buffer, readSource] in
            let count = Darwin.read(master, buffer, chunk)
            if count > 0 {
                onData(UnsafeRawBufferPointer(start: buffer, count: count))
            } else if count == 0 || (errno != EAGAIN && errno != EINTR) {
                readSource.cancel()
                onExit()
            }
        }
        let closer = DescriptorCloser(descriptor: master, sources: 2)
        readSource.setCancelHandler { [buffer] in
            closer.release()
            buffer.deallocate()
        }
        writeSource.setCancelHandler { closer.release() }
        writeSource.setEventHandler { [weak self] in self?.flush() }
        exitSource.setEventHandler { [weak self, exitSource] in
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid { self?.markReaped() }
            exitSource.cancel()
            onExit()
        }
    }

    func start() {
        guard !started else { return }
        started = true
        readSource.resume()
        exitSource.resume()
    }

    deinit {
        close()
    }

    private func markReaped() {
        writeLock.lock()
        reaped = true
        writeLock.unlock()
    }

    var readsWholeLines: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return false }
        var attributes = termios()
        guard tcgetattr(descriptor, &attributes) == 0 else { return false }
        return attributes.c_lflag & tcflag_t(ICANON) != 0
    }

    var foregroundProcess: RunningProcess? {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return nil }
        return ProcessProbe.foregroundProcess(terminal: descriptor, shell: processID)
    }

    func write(_ bytes: UnsafeRawBufferPointer) {
        guard let base = bytes.baseAddress, bytes.count > 0 else { return }
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return }
        var offset = 0
        if pendingStart == pending.count {
            offset = Self.writeAvailable(descriptor, base, bytes.count)
            guard offset >= 0 else { return }
        }
        guard offset < bytes.count else { return }
        pending.append(contentsOf: UnsafeRawBufferPointer(rebasing: bytes[offset...]))
        guard !writing else { return }
        writing = true
        writeSource.resume()
    }

    func write(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { write($0) }
    }

    var pendingByteCount: Int {
        writeLock.lock()
        defer { writeLock.unlock() }
        return pending.count - pendingStart
    }

    private func flush() {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard writing else { return }
        let start = pendingStart
        let written = pending.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            return Self.writeAvailable(descriptor, base + start, raw.count - start)
        }
        if written < 0 {
            pending.removeAll()
            pendingStart = 0
        } else if written > 0 {
            pendingStart += written
            if pendingStart == pending.count {
                pending.removeAll(keepingCapacity: pending.count <= Self.compactionThreshold)
                pendingStart = 0
            } else if pendingStart >= Self.compactionThreshold, pendingStart * 2 >= pending.count {
                pending.removeFirst(pendingStart)
                pendingStart = 0
            }
        }
        guard pendingStart == pending.count else { return }
        writing = false
        writeSource.suspend()
    }

    private static func writeAvailable(_ descriptor: Int32, _ base: UnsafeRawPointer, _ count: Int) -> Int {
        var offset = 0
        while offset < count {
            let written = Darwin.write(descriptor, base + offset, count - offset)
            if written > 0 {
                offset += written
            } else if written < 0, errno == EINTR {
                continue
            } else if written < 0, errno == EAGAIN {
                break
            } else {
                return -1
            }
        }
        return offset
    }

    func resize(columns: UInt16, rows: UInt16, widthPixels: UInt16, heightPixels: UInt16) {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return }
        _ = terminal_pty_resize(descriptor, columns, rows, widthPixels, heightPixels)
    }

    func close() {
        writeLock.lock()
        guard !closed else {
            writeLock.unlock()
            return
        }
        closed = true
        pending.removeAll()
        pendingStart = 0
        let alreadyReaped = reaped
        if !writing { writeSource.resume() }
        writing = false
        writeLock.unlock()

        if !started {
            readSource.resume()
            exitSource.resume()
        }
        writeSource.cancel()
        readSource.cancel()
        exitSource.cancel()
        guard !alreadyReaped else { return }
        kill(processID, SIGHUP)
        let pid = processID
        DispatchQueue.global(qos: .utility).async { Self.reap(pid) }
    }

    static func reap(_ pid: pid_t, grace: TimeInterval = hangupGrace) {
        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(grace)
        while Date() < deadline {
            if waitpid(pid, &status, WNOHANG) != 0 { return }
            usleep(reapPollInterval)
        }
        kill(pid, SIGKILL)
        waitpid(pid, &status, 0)
    }
}

private final class DescriptorCloser {
    private let descriptor: Int32
    private let lock = NSLock()
    private var remaining: Int

    init(descriptor: Int32, sources: Int) {
        self.descriptor = descriptor
        remaining = sources
    }

    func release() {
        lock.lock()
        remaining -= 1
        let last = remaining == 0
        lock.unlock()
        if last { Darwin.close(descriptor) }
    }
}

private func withCStrings<Result>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> Result)
    -> Result
{
    var pointers: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
    pointers.append(nil)
    defer { pointers.forEach { free($0) } }
    return pointers.withUnsafeBufferPointer { body($0.baseAddress!) }
}
