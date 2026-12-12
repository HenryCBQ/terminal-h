import Foundation
import Testing

@testable import TerminalCore

struct CommandCompletionTests {
    @Test func theFirstWordIsACommandAndLaterWordsAreFiles() {
        #expect(
            CommandCompletion.token(in: "gi", caret: 2)
                == CompletionToken(range: 0..<2, text: "gi", isCommandPosition: true))
        let file = CommandCompletion.token(in: "cat Sou", caret: 7)
        #expect(file.text == "Sou")
        #expect(!file.isCommandPosition)
        #expect(CommandCompletion.token(in: "ls | gr", caret: 7).isCommandPosition)
        #expect(CommandCompletion.token(in: "sudo mak", caret: 8).isCommandPosition)
    }

    @Test func escapedSpacesStayInsideTheToken() {
        let token = CommandCompletion.token(in: "cd Mis\\ Doc", caret: 11)
        #expect(token.text == "Mis Doc")
        #expect(token.range == 3..<11)
    }

    @Test func completesFilesAndFoldersRelativeToTheWorkingDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Mis Datos"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: root.appendingPathComponent("main.swift").path, contents: Data())
        FileManager.default.createFile(atPath: root.appendingPathComponent(".oculto").path, contents: Data())
        let token = CommandCompletion.token(in: "open M", caret: 6)
        let found = CommandCompletion.candidates(for: token, workingDirectory: root.path, commands: [])
        #expect(found == [CompletionCandidate(insertion: "Mis\\ Datos/", display: "Mis Datos/", isDirectory: true)])
        let all = CommandCompletion.candidates(
            for: CommandCompletion.token(in: "ls ", caret: 3), workingDirectory: root.path, commands: [])
        #expect(all.map(\.display) == ["main.swift", "Mis Datos/"])
    }

    @Test func completesCommandNamesAndFindsCommonPrefixes() {
        let token = CommandCompletion.token(in: "gi", caret: 2)
        let found = CommandCompletion.candidates(
            for: token, workingDirectory: nil, commands: ["git", "gitk", "go", "git"])
        #expect(found.map(\.display) == ["git", "gitk"])
        #expect(CommandCompletion.commonPrefix(["gitk", "git", "github"]) == "git")
        #expect(CommandCompletion.escaped("a b(1).txt") == "a\\ b\\(1\\).txt")
        #expect(CommandCompletion.escaped("~/x y") == "~/x\\ y")
    }
}

struct HistoryListTests {
    @Test func keepsTheLastOccurrenceOfEachCommand() {
        let list = HistoryList(["ls", "git status", "ls", " ", "make"])
        #expect(list.commands == ["git status", "ls", "make"])
    }

    @Test func suggestsTheNewestCommandWithThePrefix() {
        var list = HistoryList(["git status", "git push", "go test"])
        #expect(list.suggestion(for: "git") == "git push")
        #expect(list.suggestion(for: "git push") == nil)
        list.append("git stash")
        #expect(list.suggestion(for: "git s") == "git stash")
    }

    @Test func stepsThroughOlderAndNewerEntriesFilteredByPrefix() {
        let list = HistoryList(["git status", "ls", "git push"])
        let first = list.step(from: nil, prefix: "git", older: true)
        #expect(first?.command == "git push")
        let second = list.step(from: first?.index, prefix: "git", older: true)
        #expect(second?.command == "git status")
        #expect(list.step(from: second?.index, prefix: "git", older: true) == nil)
        #expect(list.step(from: second?.index, prefix: "git", older: false)?.command == "git push")
    }

    @Test func fuzzyMatchesRankNewerFirstOnTies() {
        let list = HistoryList(["docker ps", "git status", "docker compose up"])
        #expect(list.matches("dock").first == "docker compose up")
        #expect(list.matches("").first == "docker compose up")
    }
}
