import Foundation
import SystemProbe
import Testing
@testable import TerminalEngine

struct PseudoTerminalTests {
    private func spawn(_ script: String, onData: @escaping (UnsafeRawBufferPointer) -> Void = { _ in }) throws
        -> PseudoTerminal
    {
        let launch = ShellLaunch(
            path: "/bin/sh", arguments: ["sh", "-c", script], environment: ["PATH": "/usr/bin:/bin"],
            workingDirectory: NSTemporaryDirectory())
        let pty = try #require(
            PseudoTerminal(
                launch: launch, columns: 80, rows: 24, queue: DispatchQueue(label: "pty-test"), onData: onData,
                onExit: {}))
        pty.start()
        return pty
    }

    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return condition()
    }

    @Test func closingReapsTheShell() throws {
        let pty = try spawn("sleep 30")
        let pid = pty.processID
        #expect(ProcessProbe.isAlive(pid))
        pty.close()
        #expect(waitUntil(PseudoTerminal.hangupGrace + 1) { !ProcessProbe.isAlive(pid) })
    }

    @Test func writingToAProgramThatDoesNotReadNeverBlocks() throws {
        let pty = try spawn("stty raw -echo; sleep 30")
        Thread.sleep(forTimeInterval: 0.3)
        let start = Date()
        pty.write([UInt8](repeating: UInt8(ascii: "a"), count: 256 * 1024))
        #expect(Date().timeIntervalSince(start) < 0.2)
        #expect(pty.pendingByteCount > 0)
        pty.close()
    }

    @Test func queuedWritesReachAProgramThatReadsLater() throws {
        let lock = NSLock()
        var output = ""
        let size = 200_000
        let pty = try spawn("stty raw -echo; sleep 0.5; head -c \(size) > /dev/null; printf listo") { bytes in
            lock.lock()
            output += String(decoding: bytes, as: UTF8.self)
            lock.unlock()
        }
        Thread.sleep(forTimeInterval: 0.2)
        pty.write([UInt8](repeating: UInt8(ascii: "b"), count: size))
        let finished = waitUntil(10) {
            lock.lock()
            defer { lock.unlock() }
            return output.contains("listo")
        }
        #expect(finished)
        #expect(pty.pendingByteCount == 0)
        pty.close()
    }

    @Test func aForegroundJobIsReportedButTheIdleShellIsNot() throws {
        let idle = try spawn("set -m; sleep 0.4; sleep 30; :")
        #expect(waitUntil(1) { idle.foregroundProcess?.name == "sleep" })
        idle.close()

        let shell = try spawn("read line")
        Thread.sleep(forTimeInterval: 0.2)
        #expect(shell.foregroundProcess == nil)
        shell.close()
    }

    @Test func aPipelineWhoseFirstProcessEndedIsStillReported() throws {
        let pty = try spawn("set -m; true | sleep 30; :")
        Thread.sleep(forTimeInterval: 0.4)
        #expect(pty.foregroundProcess?.name == "sleep")
        pty.close()
    }
}
