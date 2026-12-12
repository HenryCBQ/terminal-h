import AppKit
import TerminalCore
import TerminalEngine
import TerminalUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let newWindowOffset: CGFloat = 28

    private let location = AppBundle.configLocation
    private lazy var configStore = ConfigStore(location: location)
    private var config = AppConfig.defaults
    private var engine: TerminalEngine!
    private var catalog: SnippetCatalog!
    private var palette: CommandPalette!
    private var controllers: [WorkspaceWindowController] = []
    private weak var lastActiveController: WorkspaceWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        config = loadConfig()
        engine = TerminalEngine(
            config: config, resourcesDirectory: AppBundle.resourcesDirectory, palette: AppTheme.palette)
        catalog = SnippetCatalog(bundledFile: AppBundle.bundledSnippets, userFile: location.snippetsFile)
        catalog.reload()
        logDiagnostics(catalog.loadErrors)
        palette = CommandPalette(catalog: catalog, onCommand: { [weak self] command in self?.perform(command) })

        NSApp.mainMenu = MainMenu.build(target: self)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        openWorkspace(asTab: false)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = controllers.flatMap(\.runningProcesses)
        return CloseConfirmation.confirmQuit(runningProcesses: running) ? .terminateNow : .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openWorkspace(asTab: false) }
        return true
    }

    @objc func performMenuCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let command = AppCommand(rawValue: raw) else { return }
        perform(command)
    }

    @objc func newWindowForTab(_ sender: Any?) { perform(.newTab) }

    @objc func selectTabByNumber(_ sender: NSMenuItem) {
        guard let window = activeController?.window else { return }
        let tabs = window.tabbedWindows ?? [window]
        let index = sender.tag == MainMenu.lastTabTag ? tabs.count - 1 : sender.tag - 1
        guard tabs.indices.contains(index) else { return }
        tabs[index].makeKeyAndOrderFront(nil)
    }

    func perform(_ command: AppCommand) {
        switch command {
        case .newTab: openWorkspace(asTab: true)
        case .newWindow: openWorkspace(asTab: false)
        case .splitRight: activeController?.split(.right)
        case .splitDown: activeController?.split(.down)
        case .closePane: activeController?.closeActivePane()
        case .nextPane: activeController?.cyclePane(forward: true)
        case .previousPane: activeController?.cyclePane(forward: false)
        case .clearScreen: activeController?.perform(.clearScreen)
        case .previousBlock: activeController?.perform(.previousBlock)
        case .nextBlock: activeController?.perform(.nextBlock)
        case .copyBlockOutput: activeController?.perform(.copyBlockOutput)
        case .copyBlockCommand: activeController?.perform(.copyBlockCommand)
        case .increaseFontSize: activeController?.perform(.increaseFontSize)
        case .decreaseFontSize: activeController?.perform(.decreaseFontSize)
        case .resetFontSize: activeController?.perform(.resetFontSize)
        case .showPalette: activeController.map { palette.toggle(over: $0) }
        case .toggleSidebar: activeController?.toggleSidebar()
        case .openConfig: NSWorkspace.shared.open(location.configFile)
        case .openSnippets:
            catalog.ensureUserFile()
            NSWorkspace.shared.open(location.snippetsFile)
        case .reloadConfig: reload()
        }
    }

    private var activeController: WorkspaceWindowController? {
        if let key = NSApp.keyWindow?.windowController as? WorkspaceWindowController { return key }
        if let main = NSApp.mainWindow?.windowController as? WorkspaceWindowController { return main }
        return lastActiveController ?? controllers.last
    }

    private func openWorkspace(asTab: Bool) {
        let parent = activeController
        let controller = WorkspaceWindowController(engine: engine, workingDirectory: parent?.activeWorkingDirectory)
        controller.onClose = { [weak self] closed in self?.controllers.removeAll { $0 === closed } }
        controller.onBecomeKey = { [weak self] active in self?.lastActiveController = active }
        controllers.append(controller)
        guard let window = controller.window else { return }

        if asTab, let parentWindow = parent?.window {
            parentWindow.addTabbedWindow(window, ordered: .above)
        } else if let parentWindow = parent?.window {
            window.tabbingMode = .disallowed
            window.setFrameTopLeftPoint(
                NSPoint(
                    x: parentWindow.frame.minX + Self.newWindowOffset,
                    y: parentWindow.frame.maxY - Self.newWindowOffset))
        } else {
            window.center()
        }
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        window.tabbingMode = .preferred
        controller.focusActivePane()
    }

    private func reload() {
        config = loadConfig()
        engine.apply(config)
        catalog.reload()
        logDiagnostics(catalog.loadErrors)
    }

    private func loadConfig() -> AppConfig {
        let result = configStore.load()
        if case .invalid(_, let reason) = result { logDiagnostics(["config.json: \(reason)"]) }
        return result.config
    }

    private func logDiagnostics(_ messages: [String]) {
        messages.forEach { NSLog("terminal-h: %@", $0) }
    }
}
