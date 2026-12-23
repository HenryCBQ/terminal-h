import AppKit
import TerminalCore
import TerminalEngine
import TerminalUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let newWindowOffset: CGFloat = 28

    private let location = AppBundle.configLocation
    private lazy var configStore = ConfigStore(location: location)
    private var config = AppConfig.defaults
    private var zoom = 0.0

    private var effectiveConfig: AppConfig {
        var zoomed = config
        zoomed.fontSize = min(max(config.fontSize + zoom, Self.minimumFontSize), Self.maximumFontSize)
        return zoomed
    }

    private static let minimumFontSize = 8.0
    private static let maximumFontSize = 32.0
    private var engine: TerminalEngine!
    private var services: WorkspaceServices!
    private var catalog: SnippetCatalog!
    private lazy var palette: CommandPalette = {
        let palette = CommandPalette(catalog: catalog, onCommand: { [weak self] command in self?.perform(command) })
        palette.onPreviewTheme = { [weak self] theme in self?.show(theme ?? self?.chosenTheme ?? .midnight) }
        palette.onChooseTheme = { [weak self] theme in self?.choose(theme) }
        isPaletteBuilt = true
        return palette
    }()
    private var isPaletteBuilt = false
    private var controllers: [WorkspaceWindowController] = []
    private weak var lastActiveController: WorkspaceWindowController?
    private var pendingFiles: [URL] = []
    private var launched = false
    private var chosenTheme = ThemePalette.midnight

    func applicationDidFinishLaunching(_ notification: Notification) {
        TerminalEngine.sweepStalePromptFiles()
        config = loadConfig()
        chosenTheme = ThemePalette.named(config.theme)
        AppTheme.apply(chosenTheme)
        AppTheme.setScale(fontSize: config.fontSize)
        NSApp.appearance = NSAppearance(named: chosenTheme.isLight ? .aqua : .darkAqua)
        engine = TerminalEngine(
            config: config, resourcesDirectory: AppBundle.resourcesDirectory, palette: chosenTheme)
        services = WorkspaceServices(config: config)
        catalog = SnippetCatalog(bundledFile: AppBundle.bundledSnippets, userFile: location.snippetsFile)
        catalog.reload()
        logDiagnostics(catalog.loadErrors)

        NSApp.mainMenu = MainMenu.build(target: self)
        launched = true
        if pendingFiles.isEmpty {
            openWorkspace(workingDirectory: nil)
        } else {
            open(pendingFiles)
            pendingFiles = []
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = controllers.flatMap(\.runningProcesses)
        let unsaved = controllers.flatMap(\.unsavedDocuments)
        return CloseConfirmation.confirmQuit(runningProcesses: running, unsavedDocuments: unsaved)
            ? .terminateNow : .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openWorkspace(workingDirectory: nil) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard launched else {
            pendingFiles += urls
            return
        }
        open(urls)
    }

    @objc func performMenuCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let command = AppCommand(rawValue: raw) else { return }
        perform(command)
    }

    @objc func chooseTheme(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        choose(ThemePalette.named(id))
    }

    @objc func selectTabByNumber(_ sender: NSMenuItem) {
        guard let controller = activeController else { return }
        if sender.tag == MainMenu.lastTabTag {
            controller.selectLastTab()
        } else {
            controller.selectTab(at: sender.tag - 1)
        }
    }

    func perform(_ command: AppCommand) {
        let active = activeController
        switch command {
        case .newTab: active.map { $0.newTab() } ?? openWorkspace(workingDirectory: nil)
        case .newWindow: openWorkspace(workingDirectory: active?.activeWorkingDirectory)
        case .duplicateTab: active?.duplicateCurrentTab()
        case .closeTab: active?.closeCurrentTab()
        case .nextTab: active?.cycleTab(forward: true)
        case .previousTab: active?.cycleTab(forward: false)
        case .splitRight: active?.split(.right)
        case .splitDown: active?.split(.down)
        case .closePane: active?.closeActivePane()
        case .nextPane: active?.cyclePane(forward: true)
        case .previousPane: active?.cyclePane(forward: false)
        case .openFile: chooseFiles(for: active)
        case .searchFiles: active?.searchFiles()
        case .saveFile: active?.saveActiveDocument()
        case .find: active?.showFind()
        case .findNext: active?.findNext()
        case .findPrevious: active?.findPrevious()
        case .showHistory: active?.showHistory()
        case .clearScreen: active?.perform(.clearScreen)
        case .previousBlock: active?.perform(.previousBlock)
        case .nextBlock: active?.perform(.nextBlock)
        case .copyBlockOutput: active?.perform(.copyBlockOutput)
        case .copyBlockCommand: active?.perform(.copyBlockCommand)
        case .increaseFontSize: zoom(.zoomIn, orApp: zoom + 1)
        case .decreaseFontSize: zoom(.zoomOut, orApp: zoom - 1)
        case .resetFontSize: zoom(.reset, orApp: 0)
        case .showPalette: active.map { palette.toggle(over: $0) }
        case .toggleSidebar: active?.toggleSidebar()
        case .showFiles: active?.showSidebar(.files)
        case .showSystem: active?.showSidebar(.system)
        case .showProcesses: active?.showSidebar(.processes)
        case .showApps: active?.showSidebar(.apps)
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

    private func open(_ urls: [URL]) {
        if activeController == nil, let first = urls.first {
            let directory = first.hasDirectoryPath ? first.path : first.deletingLastPathComponent().path
            openWorkspace(workingDirectory: directory)
            if first.hasDirectoryPath {
                urls.dropFirst().forEach { activeController?.openFile($0, inNewTab: true) }
                return
            }
        }
        urls.forEach { activeController?.openFile($0, inNewTab: urls.count > 1) }
    }

    private func chooseFiles(for controller: WorkspaceWindowController?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Abrir"
        if let directory = controller?.activeWorkingDirectory {
            panel.directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        }
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK else { return }
            self?.open(panel.urls)
        }
        if let window = controller?.window {
            panel.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(panel.runModal())
        }
    }

    private func openWorkspace(workingDirectory: String?) {
        let parent = activeController
        let controller = WorkspaceWindowController(
            engine: engine, services: services, workingDirectory: workingDirectory ?? parent?.activeWorkingDirectory)
        controller.onClose = { [weak self] closed in self?.controllers.removeAll { $0 === closed } }
        controller.onBecomeKey = { [weak self] active in self?.lastActiveController = active }
        controllers.append(controller)
        guard let window = controller.window else { return }
        if let parentWindow = parent?.window {
            window.setFrameTopLeftPoint(
                NSPoint(
                    x: parentWindow.frame.minX + Self.newWindowOffset,
                    y: parentWindow.frame.maxY - Self.newWindowOffset))
        } else {
            window.center()
        }
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        controller.focusActivePane()
    }

    private func show(_ theme: ThemePalette) {
        AppTheme.apply(theme)
        engine.apply(palette: theme)
        if isPaletteBuilt { palette.applyTheme() }
    }

    private func choose(_ theme: ThemePalette) {
        chosenTheme = theme
        show(theme)
        do {
            try configStore.setTheme(theme.id)
            config.theme = theme.id
        } catch {
            logDiagnostics(["config.json: \(error.localizedDescription)"])
        }
    }

    private func zoom(_ step: DocumentZoom, orApp value: Double) {
        if activeController?.zoomActiveDocument(step) != true { changeZoom(to: value) }
    }

    private func changeZoom(to value: Double) {
        let wanted = min(max(value, Self.minimumFontSize - config.fontSize), Self.maximumFontSize - config.fontSize)
        guard wanted != zoom else { return }
        zoom = wanted
        applyEffectiveConfig()
    }

    private func applyEffectiveConfig() {
        let effective = effectiveConfig
        services.config = effective
        engine.apply(effective)
        AppTheme.setScale(fontSize: effective.fontSize)
        controllers.forEach { $0.applyConfig(effective) }
    }

    private func reload() {
        let result = configStore.load()
        if case .invalid(_, let reason) = result {
            logDiagnostics(["config.json: \(reason)"])
            presentConfigError(reason, detail: ConfigCopy.keptPrevious)
        } else {
            config = result.config
            chosenTheme = ThemePalette.named(config.theme)
            show(chosenTheme)
            applyEffectiveConfig()
        }
        catalog.reload()
        logDiagnostics(catalog.loadErrors)
    }

    private func loadConfig() -> AppConfig {
        let result = configStore.load()
        if case .invalid(_, let reason) = result {
            logDiagnostics(["config.json: \(reason)"])
            DispatchQueue.main.async { [weak self] in
                self?.presentConfigError(reason, detail: ConfigCopy.usingDefaults)
            }
        }
        return result.config
    }

    private enum ConfigCopy {
        static let title = "No se pudo leer config.json"
        static let keptPrevious = "Se mantiene la configuración anterior hasta que lo corrijas."
        static let usingDefaults = "Se usan los valores por defecto hasta que lo corrijas."
        static let accept = "Aceptar"
    }

    private func presentConfigError(_ reason: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ConfigCopy.title
        alert.informativeText = detail + "\n\n" + reason
        alert.addButton(withTitle: ConfigCopy.accept)
        alert.runModal()
    }

    private func logDiagnostics(_ messages: [String]) {
        messages.forEach { NSLog("terminal-h: %@", $0) }
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(chooseTheme(_:)) {
            menuItem.state = (menuItem.representedObject as? String) == AppTheme.palette.id ? .on : .off
            return true
        }
        guard menuItem.action == #selector(performMenuCommand(_:)), let raw = menuItem.representedObject as? String,
            let command = AppCommand(rawValue: raw)
        else { return true }
        return activeController?.canPerform(command) ?? true
    }
}
