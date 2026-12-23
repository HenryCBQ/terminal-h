import AppKit
import TerminalCore
import TerminalEngine
import Testing

@testable import TerminalUI

@MainActor
struct WorkspaceTabsTests {
    private let folder: TemporaryFolder
    private let controller: WorkspaceWindowController

    init() throws {
        _ = NSApplication.shared
        folder = try TemporaryFolder()
        var config = AppConfig.defaults
        config.shell = "/bin/cat"
        config.shellIntegration = false
        controller = WorkspaceWindowController(
            engine: TerminalEngine(config: config, resourcesDirectory: nil, palette: .midnight),
            services: WorkspaceServices(config: config), workingDirectory: folder.url.path)
    }

    private var openFiles: [String?] {
        controller.tabsForTesting.map { ($0.currentPane as? FileViewerPane)?.url.lastPathComponent }
    }

    private func viewer(at index: Int) throws -> FileViewerPane {
        try #require(controller.tabsForTesting[index].currentPane as? FileViewerPane)
    }

    private func finish() {
        controller.tabsForTesting.flatMap(\.panes).forEach { $0.terminate() }
    }

    @Test func anUntouchedFileGivesItsTabToTheNextOne() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        controller.openFile(try folder.write("b", to: "b.txt"))
        #expect(openFiles == [nil, "b.txt"])
        #expect(controller.selectedTabForTesting == 1)
        controller.selectTab(at: 0)
        controller.openFile(try folder.write("c", to: "c.txt"))
        #expect(openFiles == [nil, "c.txt"])
        #expect(controller.selectedTabForTesting == 1)
    }

    @Test func aFileOpenedApartKeepsBothTabs() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        controller.openFile(try folder.write("b", to: "b.txt"), inNewTab: true)
        #expect(openFiles == [nil, "a.txt", "b.txt"])
        controller.openFile(try folder.write("c", to: "c.txt"))
        #expect(openFiles == [nil, "c.txt", "b.txt"])
    }

    @Test func aTabMarkedToStayIsNotReused() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        #expect(controller.tabsForTesting[1].item.isPreview)
        try viewer(at: 1).keepOpen()
        #expect(!controller.tabsForTesting[1].item.isPreview)
        controller.openFile(try folder.write("b", to: "b.txt"))
        #expect(openFiles == [nil, "a.txt", "b.txt"])
    }

    @Test func openingTheSameFileGoesToItsTab() throws {
        defer { finish() }
        let file = try folder.write("a", to: "a.txt")
        controller.openFile(file)
        controller.selectTab(at: 0)
        controller.openFile(file, inNewTab: true)
        #expect(openFiles == [nil, "a.txt"])
        #expect(try !viewer(at: 1).isPreview)
    }

    @Test func duplicatingATerminalKeepsItsFolder() throws {
        defer { finish() }
        controller.duplicateCurrentTab()
        #expect(controller.tabsForTesting.count == 2)
        #expect(controller.selectedTabForTesting == 1)
        #expect(controller.activeWorkingDirectory == folder.url.path)
    }

    @Test func duplicatingASplitTabCopiesItsLayout() throws {
        defer { finish() }
        controller.split(.right)
        controller.split(.down)
        controller.duplicateCurrentTab()
        let copy = controller.tabsForTesting[1]
        #expect(copy.panes.count == 3)
        #expect(copy.panes.firstIndex { $0 === copy.activePane } == 2)
        let outer = try #require(copy.container.subviews.first as? NSSplitView)
        #expect(outer.isVertical)
        #expect((outer.subviews.last as? NSSplitView)?.isVertical == false)
    }

    @Test func duplicatingAFileOpensItTwice() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        controller.duplicateCurrentTab()
        #expect(openFiles == [nil, "a.txt", "a.txt"])
        #expect(try !viewer(at: 2).isPreview)
    }
}
