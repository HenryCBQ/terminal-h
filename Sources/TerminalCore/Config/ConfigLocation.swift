import Foundation

public struct ConfigLocation: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static let userDefault = ConfigLocation(
        directory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/terminal-h", isDirectory: true)
    )

    public var configFile: URL { directory.appendingPathComponent("config.json") }
    public var snippetsFile: URL { directory.appendingPathComponent("snippets.json") }
}
