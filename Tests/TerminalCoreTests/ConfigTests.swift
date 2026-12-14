import Foundation
import Testing
@testable import TerminalCore

struct ConfigTests {
    @Test func missingKeysFallBackToDefaults() throws {
        let config = try JSONDecoder().decode(AppConfig.self, from: Data(#"{"fontSize": 15}"#.utf8))
        #expect(config.fontSize == 15)
        #expect(config.optionAsMeta == false)
        #expect(config.cursorStyle == .bar)
        #expect(config.fontFamily == nil)
    }

    @Test func obsoleteEngineKeyIsIgnored() throws {
        let config = try JSONDecoder().decode(
            AppConfig.self, from: Data(#"{"engine": "ghostty", "fontSize": 14}"#.utf8))
        #expect(config.fontSize == 14)
    }

    @Test func invalidFileReportsAndUsesDefaults() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let location = ConfigLocation(directory: directory)
        try Data("{ nope".utf8).write(to: location.configFile)
        guard case .invalid(let config, _) = ConfigStore(location: location).load() else {
            Issue.record("expected invalid")
            return
        }
        #expect(config == .defaults)
    }

    @Test func missingFileIsCreated() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let location = ConfigLocation(directory: directory)
        #expect(ConfigStore(location: location).load() == .createdDefaults(.defaults))
        #expect(FileManager.default.fileExists(atPath: location.configFile.path))
    }

    @Test func unreadableFilesAreNeverReplaced() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let location = ConfigLocation(directory: directory)
        let latin1 = Data([0x7B, 0x22, 0x66, 0x6F, 0x6E, 0x74, 0xF1, 0x22, 0x3A, 0x31, 0x7D])
        try latin1.write(to: location.configFile)
        #expect(throws: (any Error).self) { try ConfigStore(location: location).setTheme("midnight") }
        #expect(try Data(contentsOf: location.configFile) == latin1)
        try FileManager.default.removeItem(at: location.configFile)
        try FileManager.default.createSymbolicLink(
            atPath: location.configFile.path, withDestinationPath: "/Volumes/no-existe/config.json")
        guard case .invalid = ConfigStore(location: location).load() else {
            Issue.record("expected invalid")
            return
        }
        #expect(
            try FileManager.default.destinationOfSymbolicLink(atPath: location.configFile.path)
                == "/Volumes/no-existe/config.json")
    }

    @Test func commandsHaveUniqueShortcuts() {
        let shortcuts = AppCommand.allCases.compactMap(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }

    @Test func paletteRanksCommandsAndSnippets() {
        let snippets = [Snippet(category: "git", title: "Estado del repo", command: "git status")]
        let results = PaletteSearch.rank(
            query: "pesta", commands: AppCommand.allCases, snippets: snippets, lastUsed: { _ in 0 })
        #expect(results.first == .command(.newTab))
    }
}
