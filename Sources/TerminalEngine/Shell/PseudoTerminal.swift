import Darwin
import Foundation
import TerminalPty

final class PseudoTerminal {
    private static let readChunk = 65_536

    let processID: pid_t
    private let descriptor: Int32
    private let readSource: DispatchSourceRead
    private let exitSource: DispatchSourceProcess
    private var buffer: UnsafeMutableRawPointer
    private var closed = false
    private var started = false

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

        processID = pid
        descriptor = master
        buffer = UnsafeMutableRawPointer.allocate(byteCount: Self.readChunk, alignment: 1)
        readSource = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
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
        readSource.setCancelHandler { Darwin.close(master) }
        exitSource.setEventHandler { [exitSource] in
            var status: Int32 = 0
            waitpid(pid, &status, WNOHANG)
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
        buffer.deallocate()
    }

    func write(_ bytes: UnsafeRawBufferPointer) {
        guard !closed, var base = bytes.baseAddress else { return }
        var remaining = bytes.count
        while remaining > 0 {
            let written = Darwin.write(descriptor, base, remaining)
            if written < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return
            }
            remaining -= written
            base += written
        }
    }

    func write(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { write($0) }
    }

    func resize(columns: UInt16, rows: UInt16, widthPixels: UInt16, heightPixels: UInt16) {
        guard !closed else { return }
        _ = terminal_pty_resize(descriptor, columns, rows, widthPixels, heightPixels)
    }

    func close() {
        guard !closed else { return }
        closed = true
        if !started {
            readSource.resume()
            exitSource.resume()
        }
        readSource.cancel()
        exitSource.cancel()
        kill(processID, SIGHUP)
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
