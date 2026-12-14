import AppKit
import TerminalCore
import Testing

@testable import TerminalPanels

@MainActor
struct FilesPanelControllerTests {
    @Test func listsTheFolderAndSearchesIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("src/core"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("src/core/main.swift"))
        try Data("x".utf8).write(to: root.appendingPathComponent("README.md"))
        defer { try? FileManager.default.removeItem(at: root) }
        let panel = FilesPanelController(
            palette: .midnight,
            actions: SidebarActions(openFile: { _ in }, insertText: { _ in }, changeDirectory: { _ in }))
        panel.view.frame = NSRect(x: 0, y: 0, width: 300, height: 600)
        panel.update(SidebarContext(title: "", workingDirectory: root.path, runningProcess: nil))
        panel.setActive(true)
        let outline = try #require(panel.outlineForTesting)
        let deadline = Date().addingTimeInterval(5)
        while outline.numberOfRows < 2 && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(outline.numberOfRows == 2)
        panel.searchForTesting("main")
        while (outline.item(atRow: 0) as? FileNode)?.name != "main.swift" && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect((outline.item(atRow: 0) as? FileNode)?.name == "main.swift")
        #expect(outline.numberOfRows == 1)
        panel.searchForTesting("")
        #expect(outline.numberOfRows == 2)
    }
}
