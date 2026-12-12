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
        if let data = try? Data(contentsOf: location.configFile) {
            do {
                return .loaded(try JSONDecoder().decode(AppConfig.self, from: data))
            } catch {
                return .invalid(.defaults, reason: String(describing: error))
            }
        }
        try? write(.defaults)
        return .createdDefaults(.defaults)
    }

    public func write(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: location.directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: location.configFile, options: .atomic)
    }
}
