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

struct CommandCompletionHomeTests {
    @Test func expandsTheCurrentUserAndOtherUsersHomes() {
        let lookup: CommandCompletion.HomeLookup = { $0 == "bob" ? "/Users/bob" : nil }
        #expect(CommandCompletion.expandingTilde("~/src/", home: "/Users/me", homeOfUser: lookup) == "/Users/me/src/")
        #expect(
            CommandCompletion.expandingTilde("~bob/src/", home: "/Users/me", homeOfUser: lookup) == "/Users/bob/src/")
        #expect(CommandCompletion.expandingTilde("~nobody/", home: "/Users/me", homeOfUser: lookup) == nil)
        #expect(CommandCompletion.expandingTilde("src/", home: "/Users/me", homeOfUser: lookup) == "src/")
    }

    @Test func completesInsideAnotherUsersHome() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Proyectos"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let token = CommandCompletion.token(in: "cd ~bob/Pro", caret: 11)
        let found = CommandCompletion.candidates(
            for: token, workingDirectory: nil, commands: [], home: "/nonexistent",
            homeOfUser: { $0 == "bob" ? root.path : nil })
        #expect(found.map(\.insertion) == ["~bob/Proyectos/"])
        let unknown = CommandCompletion.candidates(
            for: CommandCompletion.token(in: "cd ~zed/", caret: 8), workingDirectory: nil, commands: [],
            homeOfUser: { _ in nil })
        #expect(unknown.isEmpty)
    }

    @Test func listingStopsAtTheEntryBudget() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<50 { try Data().write(to: root.appendingPathComponent("f\(index)")) }
        let all = CommandCompletion.matchingNames(in: root.path, prefix: "f")
        #expect(all.count == 50)
        let bounded = CommandCompletion.matchingNames(
            in: root.path, prefix: "f", budget: CompletionBudget(entryLimit: 10, timeLimit: 5))
        #expect(bounded.count == 10)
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

struct HistorySearchTests {
    @Test func fuzzySearchIgnoresCaseAndAccentsAndPrefersWordStarts() {
        var list = HistoryList(["echo Canción", "docker compose up", "dockerd --config x"])
        #expect(list.matches("cancion") == ["echo Canción"])
        #expect(list.matches("com").first == "docker compose up")
        list.append("echo Canción")
        #expect(list.commands.last == "echo Canción")
        #expect(list.matches("CANCI") == ["echo Canción"])
    }

    @Test func appendKeepsSearchInSyncWhenTrimmingToCapacity() {
        var list = HistoryList((0..<HistoryList.capacity).map { "cmd\($0)" })
        list.append("nuevo comando")
        #expect(list.commands.count == HistoryList.capacity)
        #expect(list.matches("nuevo") == ["nuevo comando"])
        #expect(!list.matches("cmd0").contains("cmd0"))
    }

    @Test func quotedPathsAndLaterLinesAreCompleted() {
        let quoted = CommandCompletion.token(in: "cd \"Mis Doc", caret: 11)
        #expect(quoted.text == "Mis Doc")
        #expect(quoted.range == 3..<11)
        #expect(!quoted.isCommandPosition)
        let second = CommandCompletion.token(in: "ls\ngi", caret: 5)
        #expect(second.isCommandPosition)
        #expect(second.text == "gi")
        #expect(!CommandCompletion.token(in: "ls \\\n-l", caret: 7).isCommandPosition)
    }
}
