import Foundation

public struct ProcessTraffic: Equatable, Sendable {
    public let received: Double
    public let sent: Double

    public init(received: Double, sent: Double) {
        self.received = received
        self.sent = sent
    }

    public var total: Double { received + sent }
}

public struct TrafficCounters: Equatable, Sendable {
    public let received: UInt64
    public let sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }
}

public final class ProcessTrafficSampler {
    private static let executable = URL(fileURLWithPath: "/usr/bin/nettop")
    private static let arguments = ["-P", "-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
    private static let timeout: TimeInterval = 3
    private static let pidSeparator: Character = "."
    private static let fieldSeparator: Character = ","

    private var previous: [Int32: TrafficCounters]?
    private var previousTime: TimeInterval?

    public init() {}

    public func reset() {
        previous = nil
        previousTime = nil
    }

    public func sample() -> [Int32: ProcessTraffic]? {
        guard let output = Self.runNettop() else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let counters = Self.parse(output)
        defer {
            previous = counters
            previousTime = now
        }
        guard let previous, let previousTime else { return nil }
        return Self.rates(from: previous, to: counters, elapsed: now - previousTime)
    }

    public static func parse(_ output: String) -> [Int32: TrafficCounters] {
        var result: [Int32: TrafficCounters] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            var fields = line.split(separator: fieldSeparator, omittingEmptySubsequences: false)
            if fields.last?.isEmpty == true { fields.removeLast() }
            guard fields.count >= 3, let sent = UInt64(fields[fields.count - 1]),
                let received = UInt64(fields[fields.count - 2])
            else { continue }
            let label = fields.dropLast(2).joined(separator: String(fieldSeparator))
            guard let dot = label.lastIndex(of: pidSeparator), let pid = Int32(label[label.index(after: dot)...]),
                pid > 0
            else { continue }
            let existing = result[pid]
            result[pid] = TrafficCounters(
                received: received + (existing?.received ?? 0), sent: sent + (existing?.sent ?? 0))
        }
        return result
    }

    public static func rates(
        from previous: [Int32: TrafficCounters], to current: [Int32: TrafficCounters], elapsed: TimeInterval
    ) -> [Int32: ProcessTraffic] {
        guard elapsed > 0 else { return [:] }
        var result: [Int32: ProcessTraffic] = [:]
        for (pid, now) in current {
            guard let before = previous[pid] else { continue }
            let received = now.received >= before.received ? Double(now.received - before.received) : 0
            let sent = now.sent >= before.sent ? Double(now.sent - before.sent) : 0
            guard received > 0 || sent > 0 else { continue }
            result[pid] = ProcessTraffic(received: received / elapsed, sent: sent / elapsed)
        }
        return result
    }

    private static func runNettop() -> String? {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let watchdog = DispatchWorkItem { [process] in
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
