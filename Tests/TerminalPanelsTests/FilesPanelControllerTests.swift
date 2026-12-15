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

    private func makeTree() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("app/src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("other"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("app/src/main.swift"))
        return root.standardizedFileURL
    }

    private func makePanel() -> FilesPanelController {
        let panel = FilesPanelController(
            palette: .midnight,
            actions: SidebarActions(openFile: { _ in }, insertText: { _ in }, changeDirectory: { _ in }))
        panel.view.frame = NSRect(x: 0, y: 0, width: 300, height: 600)
        return panel
    }

    private func context(_ directory: URL, pane: Int, document: URL? = nil) -> SidebarContext {
        SidebarContext(
            title: "", workingDirectory: directory.path, runningProcess: nil, paneID: pane,
            documentPath: document?.path)
    }

    @Test func aNewTabInTheSameFolderBringsTheSidebarBack() throws {
        let tree = try makeTree()
        defer { try? FileManager.default.removeItem(at: tree) }
        let app = tree.appendingPathComponent("app")
        let panel = makePanel()
        panel.update(context(app, pane: 1))
        panel.goUpForTesting()
        #expect(panel.rootPathForTesting == tree.path)
        panel.update(context(app, pane: 2))
        #expect(panel.rootPathForTesting == app.path)
    }

    @Test func theSameTabKeepsManualNavigationUntilItChangesFolder() throws {
        let tree = try makeTree()
        defer { try? FileManager.default.removeItem(at: tree) }
        let app = tree.appendingPathComponent("app")
        let panel = makePanel()
        panel.update(context(app, pane: 1))
        panel.goUpForTesting()
        panel.update(context(app, pane: 1))
        #expect(panel.rootPathForTesting == tree.path)
        let other = tree.appendingPathComponent("other")
        panel.update(context(other, pane: 1))
        #expect(panel.rootPathForTesting == other.path)
    }

    @Test func switchingBetweenTabsFollowsEachFolder() throws {
        let tree = try makeTree()
        defer { try? FileManager.default.removeItem(at: tree) }
        let app = tree.appendingPathComponent("app")
        let other = tree.appendingPathComponent("other")
        let panel = makePanel()
        panel.update(context(app, pane: 1))
        panel.update(context(other, pane: 2))
        #expect(panel.rootPathForTesting == other.path)
        panel.update(context(app, pane: 1))
        #expect(panel.rootPathForTesting == app.path)
    }

    @Test func aFileInsideTheFolderDoesNotMoveTheSidebar() throws {
        let tree = try makeTree()
        defer { try? FileManager.default.removeItem(at: tree) }
        let app = tree.appendingPathComponent("app")
        let file = app.appendingPathComponent("src/main.swift")
        let panel = makePanel()
        panel.update(context(app, pane: 1))
        panel.update(context(file.deletingLastPathComponent(), pane: 2, document: file))
        #expect(panel.rootPathForTesting == app.path)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("elsewhere.txt")
        panel.update(context(outside.deletingLastPathComponent(), pane: 3, document: outside))
        #expect(panel.rootPathForTesting == outside.deletingLastPathComponent().standardizedFileURL.path)
    }
}
