import Foundation
import Testing

@testable import TerminalCore

struct ShellHistoryTests {
    private func data(_ text: String) -> Data {
        Data(text.utf8)
    }

    @Test func zshPlainAndExtendedLines() {
        let entries = ShellHistory.parseZsh(data("ls\n: 1700000000:0;git status\n: 1700000005:3;make\n"))
        #expect(
            entries == [
                HistoryEntry(command: "ls", timestamp: nil),
                HistoryEntry(command: "git status", timestamp: Date(timeIntervalSince1970: 1_700_000_000)),
                HistoryEntry(command: "make", timestamp: Date(timeIntervalSince1970: 1_700_000_005)),
            ])
    }

    @Test func zshMultilineCommandsJoinContinuations() {
        let entries = ShellHistory.parseZsh(data(": 1700000000:0;for f in *; do\\\n  echo $f\\\ndone\npwd\n"))
        #expect(entries.map(\.command) == ["for f in *; do\n  echo $f\ndone", "pwd"])
        #expect(entries[0].timestamp == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(entries[1].timestamp == nil)
    }

    @Test func zshMetafiedBytesAreDecoded() {
        let bytes: [UInt8] = Array("echo ".utf8) + [0xC3, 0x83, 0xB1 ^ 0x20] + Array("\n".utf8)
        #expect(ShellHistory.parseZsh(Data(bytes)).map(\.command) == ["echo ñ"])
    }

    @Test func zshToleratesInvalidUTF8() {
        let bytes: [UInt8] = Array("echo ".utf8) + [0xFF, 0xFE] + Array("\nls\n".utf8)
        let entries = ShellHistory.parseZsh(Data(bytes))
        #expect(entries.count == 2)
        #expect(entries[0].command.hasPrefix("echo "))
        #expect(entries[1].command == "ls")
    }

    @Test func bashTimestampCommentsApplyToTheNextCommand() {
        let entries = ShellHistory.parseBash(data("#1700000000\nls -la\ncd /tmp\n#comentario\n"))
        #expect(
            entries == [
                HistoryEntry(command: "ls -la", timestamp: Date(timeIntervalSince1970: 1_700_000_000)),
                HistoryEntry(command: "cd /tmp", timestamp: nil),
                HistoryEntry(command: "#comentario", timestamp: nil),
            ])
    }

    @Test func fishEntriesWithEscapes() {
        let text = "- cmd: echo a\\\\b\\nc\n  when: 1700000000\n  paths:\n    - /tmp\n- cmd: ls\n  when: 1700000009\n"
        #expect(
            ShellHistory.parseFish(data(text)) == [
                HistoryEntry(command: "echo a\\b\nc", timestamp: Date(timeIntervalSince1970: 1_700_000_000)),
                HistoryEntry(command: "ls", timestamp: Date(timeIntervalSince1970: 1_700_000_009)),
            ])
    }

    @Test func deduplicatedKeepsTheLastOccurrence() {
        let entries = ["a", "b", "a", "c", "b"].map { HistoryEntry(command: $0, timestamp: nil) }
        #expect(ShellHistory.deduplicated(entries).map(\.command) == ["a", "c", "b"])
    }

    @Test func loadMergesFilesByTimestamp() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try data("plain\n: 1700000010:0;zsh late\n").write(to: home.appendingPathComponent(".zsh_history"))
        try data("#1700000005\nbash middle\n").write(to: home.appendingPathComponent(".bash_history"))
        let fish = home.appendingPathComponent(".local/share/fish")
        try FileManager.default.createDirectory(at: fish, withIntermediateDirectories: true)
        try data("- cmd: fish early\n  when: 1700000001\n").write(to: fish.appendingPathComponent("fish_history"))
        let entries = ShellHistory.load(home: home, environment: [:])
        #expect(entries.map(\.command) == ["plain", "fish early", "bash middle", "zsh late"])
    }

    @Test func loadPrefersHistfile() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try data("ignored\n").write(to: home.appendingPathComponent(".zsh_history"))
        try data("#1700000000\nfrom histfile\n").write(to: home.appendingPathComponent("custom_history"))
        let entries = ShellHistory.load(home: home, environment: ["HISTFILE": "~/custom_history"])
        #expect(entries.map(\.command) == ["from histfile"])
    }

    @Test func loadWithNoFilesIsEmpty() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(ShellHistory.load(home: home, environment: [:]).isEmpty)
    }

    private func temporaryHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func oversizedTimestampsDoNotCrash() {
        let zsh = ShellHistory.parseZsh(Data(": 9223372036854775808:0;ls\n: 1700000000:0;pwd\n".utf8))
        #expect(zsh.map(\.command).contains("pwd"))
        let bash = ShellHistory.parseBash(Data("#9223372036854775808\nls\n".utf8))
        #expect(bash.map(\.command).contains("ls"))
    }
}
