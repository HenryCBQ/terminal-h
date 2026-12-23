import Foundation
import Testing

@testable import TerminalUI

@MainActor
struct GitBranchMonitorTests {
    private func wait(until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(condition())
    }

    @Test func aBranchChangedElsewhereIsNoticed() async throws {
        let folder = try TemporaryFolder()
        try folder.write("ref: refs/heads/main\n", to: ".git/HEAD")
        let nested = try folder.write("x", to: "src/a.txt").deletingLastPathComponent().path
        let monitor = GitBranchMonitor()
        var transitions: [[String?]] = []
        monitor.onChange = { transitions.append([$1, $2]) }
        monitor.track([nested])
        try await wait { monitor.branch(for: nested) == "main" }
        for name in ["feat/uno", "dos"] {
            try folder.write("ref: refs/heads/\(name)\n", to: ".git/HEAD")
            try await wait { monitor.branch(for: nested) == name }
        }
        #expect(transitions == [[nil, "main"], ["main", "feat/uno"], ["feat/uno", "dos"]])
    }

    @Test func aRepositoryCreatedLaterAppearsOnRefresh() async throws {
        let folder = try TemporaryFolder()
        let path = folder.url.path
        let monitor = GitBranchMonitor()
        monitor.track([path])
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(monitor.branch(for: path) == nil)
        try folder.write("ref: refs/heads/main\n", to: ".git/HEAD")
        monitor.refresh()
        try await wait { monitor.branch(for: path) == "main" }
    }

    @Test func foldersNoLongerTrackedAreForgotten() async throws {
        let folder = try TemporaryFolder()
        try folder.write("ref: refs/heads/main\n", to: ".git/HEAD")
        let monitor = GitBranchMonitor()
        monitor.track([folder.url.path])
        try await wait { monitor.branch(for: folder.url.path) == "main" }
        monitor.track([])
        #expect(monitor.branch(for: folder.url.path) == nil)
    }
}
