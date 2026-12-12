import Foundation

public struct BrewPackage: Equatable, Sendable {
    public let name: String
    public let version: String
    public let isCask: Bool

    public init(name: String, version: String, isCask: Bool) {
        self.name = name
        self.version = version
        self.isCask = isCask
    }
}

public enum HomebrewInventory {
    private static let candidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
    private static let killGrace: TimeInterval = 1

    public static func executable(
        fileExists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        candidates.first(where: fileExists)
    }

    public static func parse(versionsOutput: String, isCask: Bool) -> [BrewPackage] {
        versionsOutput.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, let name = fields.first, let version = fields.last else { return nil }
            return BrewPackage(name: String(name), version: String(version), isCask: isCask)
        }
    }

    public static func list(timeout: TimeInterval = 10) -> [BrewPackage] {
        guard let brew = executable() else { return [] }
        let deadline = Date().addingTimeInterval(timeout)
        var packages: [BrewPackage] = []
        for isCask in [false, true] {
            let kind = isCask ? "--cask" : "--formula"
            guard let output = run(brew, ["list", kind, "--versions"], until: deadline) else { return packages }
            packages += parse(versionsOutput: output, isCask: isCask)
        }
        return packages
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func set(_ value: Data) {
            lock.lock()
            data = value
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private static func run(_ executable: String, _ arguments: [String], until deadline: Date) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let reading = DispatchGroup()
        let box = OutputBox()
        do {
            try process.run()
        } catch {
            return nil
        }
        let handle = output.fileHandleForReading
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            box.set(handle.readDataToEndOfFile())
            reading.leave()
        }
        let remaining = max(0, deadline.timeIntervalSinceNow)
        guard reading.wait(timeout: .now() + remaining) == .success else {
            kill(process.processIdentifier, SIGKILL)
            _ = reading.wait(timeout: .now() + killGrace)
            return nil
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: box.get(), as: UTF8.self)
    }
}
