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

    public static func executable(
        fileExists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        candidates.first(where: fileExists)
    }

    public static func installDirectories(
        executable: String,
        directoryExists: (String) -> Bool = { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    ) -> [String] {
        let prefix = URL(fileURLWithPath: executable).deletingLastPathComponent().deletingLastPathComponent()
        return ["Cellar", "Caskroom"].map { prefix.appendingPathComponent($0).path }.filter(directoryExists)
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

    private static func run(_ executable: String, _ arguments: [String], until deadline: Date) -> String? {
        var environment = ProcessInfo.processInfo.environment
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        guard
            case .finished(let status, let output) = BoundedCommand.run(
                executable, arguments, environment: environment, until: deadline),
            status == 0
        else { return nil }
        return String(decoding: output, as: UTF8.self)
    }
}
