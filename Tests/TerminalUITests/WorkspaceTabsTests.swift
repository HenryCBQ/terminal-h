import AppKit
import TerminalCore
import TerminalEngine
import TerminalViewers
import Testing

@testable import TerminalUI

@MainActor
struct WorkspaceTabsTests {
    private let folder: TemporaryFolder
    private let controller: WorkspaceWindowController
    private let external = ExternalRecorder()

    init() throws {
        _ = NSApplication.shared
        folder = try TemporaryFolder()
        var config = AppConfig.defaults
        config.shell = "/bin/cat"
        config.shellIntegration = false
        let services = WorkspaceServices(config: config)
        services.externalFiles = external.files
        controller = WorkspaceWindowController(
            engine: TerminalEngine(config: config, resourcesDirectory: nil, palette: .midnight),
            services: services, workingDirectory: folder.url.path)
    }

    private var openFiles: [String?] {
        controller.tabs.tabs.map { ($0.currentPane as? FileViewerPane)?.url.lastPathComponent }
    }

    private func viewer(at index: Int) throws -> FileViewerPane {
        try #require(controller.tabs.tabs[index].currentPane as? FileViewerPane)
    }

    private func finish() {
        controller.tabs.tabs.flatMap(\.panes).forEach { $0.terminate() }
    }

    @Test func anUntouchedFileGivesItsTabToTheNextOne() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        controller.openFile(try folder.write("b", to: "b.txt"))
        #expect(openFiles == [nil, "b.txt"])
        #expect(controller.tabs.selectedIndex == 1)
        controller.selectTab(at: 0)
        controller.openFile(try folder.write("c", to: "c.txt"))
        #expect(openFiles == [nil, "c.txt"])
        #expect(controller.tabs.selectedIndex == 1)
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
        #expect(controller.tabs.tabs[1].item.isPreview)
        try viewer(at: 1).keepOpen()
        #expect(!controller.tabs.tabs[1].item.isPreview)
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

    @Test func anImageGoesToItsAppWithoutATab() throws {
        defer { finish() }
        controller.openFile(try folder.write("a", to: "a.txt"))
        let photo = try folder.write("x", to: "foto.png")
        controller.openFile(photo)
        controller.openFile(photo, inNewTab: true)
        #expect(external.opened == [photo, photo])
        #expect(openFiles == [nil, "a.txt"])
    }

    @Test func anArchiveIsShownInFinder() throws {
        defer { finish() }
        let archive = try folder.write("PK\u{0}", to: "a.zip")
        controller.openFile(archive)
        #expect(external.revealed == [archive])
        #expect(external.opened.isEmpty)
        #expect(openFiles == [nil])
    }

    @Test func duplicatingATerminalKeepsItsFolder() throws {
        defer { finish() }
        controller.duplicateCurrentTab()
        #expect(controller.tabs.tabs.count == 2)
        #expect(controller.tabs.selectedIndex == 1)
        #expect(controller.activeWorkingDirectory == folder.url.path)
    }

    @Test func duplicatingASplitTabCopiesItsLayout() throws {
        defer { finish() }
        controller.split(.right)
        controller.split(.down)
        controller.duplicateCurrentTab()
        let copy = controller.tabs.tabs[1]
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

private final class ExternalRecorder {
    private(set) var opened: [URL] = []
    private(set) var revealed: [URL] = []

    var files: ExternalFiles {
        ExternalFiles(
            defaultApp: { _ in URL(fileURLWithPath: "/System/Applications/Preview.app") },
            open: { [weak self] in self?.opened.append($0) }, reveal: { [weak self] in self?.revealed.append($0) })
    }
}
