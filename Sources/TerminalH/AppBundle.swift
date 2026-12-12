import Foundation
import TerminalCore

enum AppBundle {
    static var resourcesDirectory: URL? {
        if let override = ProcessInfo.processInfo.environment["TERMINAL_H_RESOURCES"] {
            return URL(fileURLWithPath: override)
        }
        return Bundle.main.resourceURL
    }

    static var configLocation: ConfigLocation {
        guard let override = ProcessInfo.processInfo.environment["TERMINAL_H_CONFIG_DIR"], !override.isEmpty else {
            return .userDefault
        }
        return ConfigLocation(directory: URL(fileURLWithPath: override, isDirectory: true))
    }

    static var bundledSnippets: URL? {
        resourcesDirectory?.appendingPathComponent("snippets/default.json")
    }
}
