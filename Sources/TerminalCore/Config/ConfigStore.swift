import Foundation

public enum ConfigLoadResult: Equatable, Sendable {
    case loaded(AppConfig)
    case createdDefaults(AppConfig)
    case invalid(AppConfig, reason: String)

    public var config: AppConfig {
        switch self {
        case .loaded(let config), .createdDefaults(let config), .invalid(let config, _):
            return config
        }
    }
}

public struct ConfigStore: Sendable {
    public let location: ConfigLocation

    public init(location: ConfigLocation) {
        self.location = location
    }

    public func load() -> ConfigLoadResult {
        do {
            let data = try Data(contentsOf: location.configFile)
            do {
                return .loaded(try JSONDecoder().decode(AppConfig.self, from: data))
            } catch {
                return .invalid(.defaults, reason: String(describing: error))
            }
        } catch {
            guard !Self.exists(location.configFile) else {
                return .invalid(.defaults, reason: error.localizedDescription)
            }
        }
        try? write(.defaults)
        return .createdDefaults(.defaults)
    }

    public func setTheme(_ id: String) throws {
        let file = location.configFile
        let current: String
        if Self.exists(file) {
            current = try String(contentsOf: file, encoding: .utf8)
        } else {
            current = "{\n}\n"
        }
        let updated = ConfigText.setting("theme", to: id, in: current)
        guard let data = updated.data(using: .utf8),
            (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
        else { throw CocoaError(.coderInvalidValue) }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file.resolvingSymlinksInPath(), options: .atomic)
    }

    static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    public func write(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: location.directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: location.configFile, options: .atomic)
    }
}
