import Foundation
import SystemProbe
import TerminalCore
internal import GhosttyVt

protocol TerminalSessionDelegate: AnyObject {
    func sessionDidChangeTitle(_ title: String)
    func sessionDidChangeWorkingDirectory(_ path: String)
    func sessionDidRingBell()
    func sessionDidExit()
}

protocol SessionClipboard: AnyObject {
    func write(_ text: String)
}

struct SessionGrid: Equatable {
    var columns: UInt16
    var rows: UInt16
    var cellWidthPixels: UInt32
    var cellHeightPixels: UInt32
    var widthPixels: UInt16
    var heightPixels: UInt16
}

final class TerminalSession {
    private static let initialGrid = (columns: UInt16(80), rows: UInt16(24))
    private static let clearSequence = Array("\u{1B}[H\u{1B}[2J\u{1B}[3J".utf8)
    private static let formFeed: UInt8 = 0x0C
    private static let carriageReturn: UInt8 = 0x0D
    static let foregroundCacheLifetime: TimeInterval = 0.5

    let terminal: VTTerminal
    weak var delegate: TerminalSessionDelegate?
    var clipboard: SessionClipboard?
    var onOutput: (() -> Void)?
    var confirmUnsafePaste: ((String) -> Bool)?

    private let launch: ShellLaunch
    let ioQueue = DispatchQueue(label: "terminal-h.vt.io", qos: .userInteractive)
    private var pty: PseudoTerminal?
    private var cachedForeground: (process: RunningProcess?, sampledAt: Date)?
    private let titleLock = NSLock()
    private var pendingTitle: String?
    private var bellPending = false
    private(set) var isClosed = false
    private(set) var workingDirectory: String?

    init?(config: AppConfig, palette: ThemePalette, resourcesDirectory: URL?, workingDirectory: String?) {
        guard
            let terminal = VTTerminal(
                columns: Self.initialGrid.columns, rows: Self.initialGrid.rows, scrollbackLines: config.scrollback,
                palette: palette, cursorStyle: config.cursorStyle, cursorBlink: config.cursorBlink)
        else { return nil }
        self.terminal = terminal
        self.workingDirectory = workingDirectory
        promptFile = config.inputEditor && config.shellIntegration ? Self.makePromptFile() : nil
        launch = ShellLaunchBuilder.make(
            config: config, baseEnvironment: ProcessInfo.processInfo.environment,
            resourcesDirectory: resourcesDirectory, workingDirectory: workingDirectory,
            userShell: Self.loginShell(), homeDirectory: NSHomeDirectory(), promptFile: promptFile?.path)
        wireTerminal()
    }

    deinit {
        terminal.setWritePty(nil)
        pty?.close()
        if let promptFile { try? FileManager.default.removeItem(at: promptFile) }
    }

    private let promptFile: URL?

    var shellPrompt: String? {
        guard let promptFile, let data = try? Data(contentsOf: promptFile), !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static let promptFileLifetime: TimeInterval = 24 * 60 * 60

    static var promptDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("terminal-h-prompts")
    }

    @discardableResult
    static func sweepStalePromptFiles(
        in directory: URL = promptDirectory, olderThan lifetime: TimeInterval = promptFileLifetime, now: Date = Date()
    ) -> Int {
        let manager = FileManager.default
        guard
            let files = try? manager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        else { return 0 }
        var removed = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true, let modified = values.contentModificationDate,
                now.timeIntervalSince(modified) > lifetime
            else { continue }
            if (try? manager.removeItem(at: file)) != nil { removed += 1 }
        }
        return removed
    }

    private static func makePromptFile() -> URL? {
        let directory = promptDirectory
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        return directory.appendingPathComponent(UUID().uuidString)
    }

    var isRunning: Bool { pty != nil }

    var foregroundProcess: RunningProcess? { foregroundProcess(at: Date()) }

    func foregroundProcess(at now: Date) -> RunningProcess? {
        if let cachedForeground, now.timeIntervalSince(cachedForeground.sampledAt) < Self.foregroundCacheLifetime {
            return cachedForeground.process
        }
        let process = pty?.foregroundProcess
        cachedForeground = (process, now)
        return process
    }

    func invalidateForegroundProcess() { cachedForeground = nil }

    var shellProcessID: Int32? { pty?.processID }

    func start(grid: SessionGrid) {
        guard pty == nil, !isClosed else { return }
        resize(grid)
        let terminal = terminal
        guard FileManager.default.isExecutableFile(atPath: launch.path) else {
            feedLocally("terminal-h: no se pudo iniciar \(launch.path): no existe o no es ejecutable\r\n")
            return
        }
        guard
            let pty = PseudoTerminal(
                launch: launch, columns: grid.columns, rows: grid.rows, queue: ioQueue,
                onData: { [weak self] bytes in
                    terminal.feed(bytes)
                    self?.onOutput?()
                },
                onExit: { [weak self] in
                    DispatchQueue.main.async { self?.handleExit() }
                })
        else {
            feedLocally("terminal-h: no se pudo iniciar \(launch.path)\r\n")
            return
        }
        self.pty = pty
        terminal.setWritePty { bytes in pty.write(bytes) }
        pty.resize(
            columns: grid.columns, rows: grid.rows, widthPixels: grid.widthPixels, heightPixels: grid.heightPixels)
        pty.start()
    }

    func resize(_ grid: SessionGrid) {
        terminal.resize(
            columns: grid.columns, rows: grid.rows, cellWidthPixels: grid.cellWidthPixels,
            cellHeightPixels: grid.cellHeightPixels)
        pty?.resize(
            columns: grid.columns, rows: grid.rows, widthPixels: grid.widthPixels, heightPixels: grid.heightPixels)
        onOutput?()
    }

    func write(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        pty?.write(bytes)
    }

    func paste(_ text: String) {
        let bracketed = terminal.mode(2004)
        guard !text.isEmpty, let encoded = Self.pasteEncoded(text, bracketed: bracketed) else { return }
        terminal.scrollToBottom()
        write(encoded)
        onOutput?()
    }

    func pasteFromUser(_ text: String) {
        let bracketed = terminal.mode(2004)
        guard !text.isEmpty, let encoded = Self.pasteEncoded(text, bracketed: bracketed) else { return }
        if Self.pasteNeedsConfirmation(text, bracketed: bracketed), confirmUnsafePaste?(text) == false { return }
        terminal.scrollToBottom()
        write(encoded)
        onOutput?()
    }

    func submit() { write([Self.carriageReturn]) }

    func execute(_ command: String) {
        terminal.scrollToBottom()
        if let typed = Self.typedCommand(command) {
            write(typed)
            onOutput?()
            return
        }
        write(Self.lineClear)
        paste(command)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.multilineSubmitDelay) { [weak self] in
            self?.submit()
        }
    }

    static let lineClear: [UInt8] = [0x05, 0x15]
    static let multilineSubmitDelay: TimeInterval = 0.05

    static func typedCommand(_ command: String) -> [UInt8]? {
        let bytes = Array(command.utf8)
        guard !bytes.contains(where: { $0 < 0x20 || $0 == 0x7F }) else { return nil }
        return lineClear + bytes + [carriageReturn]
    }

    func clearScreen() {
        guard !terminal.isAlternateScreen else { return }
        let terminal = terminal
        ioQueue.async { [weak self] in
            Self.clearSequence.withUnsafeBytes { terminal.feed($0) }
            self?.onOutput?()
        }
        if pty?.readsWholeLines == false { write([Self.formFeed]) }
    }

    func reportFocus(_ focused: Bool) {
        guard terminal.mode(1004) else { return }
        var buffer = [UInt8](repeating: 0, count: 8)
        var written = 0
        let event = focused ? GHOSTTY_FOCUS_GAINED : GHOSTTY_FOCUS_LOST
        guard ghostty_focus_encode(event, &buffer, buffer.count, &written) == GHOSTTY_SUCCESS else { return }
        write(Array(buffer.prefix(written)))
    }

    func apply(_ config: AppConfig) {
        terminal.apply(
            scrollbackLines: config.scrollback, cursorStyle: config.cursorStyle, cursorBlink: config.cursorBlink)
        onOutput?()
    }

    func terminate() {
        isClosed = true
        terminal.setWritePty(nil)
        pty?.close()
        pty = nil
        cachedForeground = nil
    }

    func feedLocally(_ text: String) {
        Array(text.utf8).withUnsafeBytes { terminal.feed($0) }
        onOutput?()
    }

    static func pasteNeedsConfirmation(_ text: String, bracketed: Bool) -> Bool {
        guard !bracketed else { return false }
        var bytes = Array(text.utf8)
        return !bytes.withUnsafeMutableBufferPointer { pointer in
            pointer.withMemoryRebound(to: CChar.self) { ghostty_paste_is_safe($0.baseAddress, $0.count) }
        }
    }

    static func pasteEncoded(_ text: String, bracketed: Bool) -> [UInt8]? {
        var data = Array(text.utf8)
        var needed = 0
        _ = data.withUnsafeMutableBufferPointer { pointer in
            pointer.withMemoryRebound(to: CChar.self) {
                ghostty_paste_encode($0.baseAddress, $0.count, bracketed, nil, 0, &needed)
            }
        }
        guard needed > 0 else { return nil }
        var output = [UInt8](repeating: 0, count: needed)
        var written = 0
        let result = data.withUnsafeMutableBufferPointer { pointer in
            pointer.withMemoryRebound(to: CChar.self) { input in
                output.withUnsafeMutableBufferPointer {
                    ghostty_paste_encode(input.baseAddress, input.count, bracketed, $0.baseAddress, $0.count, &written)
                }
            }
        }
        guard result == GHOSTTY_SUCCESS else { return nil }
        return Array(output.prefix(written))
    }

    private func handleExit() {
        guard !isClosed else { return }
        isClosed = true
        delegate?.sessionDidExit()
    }

    private func wireTerminal() {
        let hostNames: Set<String> = [Self.currentHostName()]
        terminal.onRenderHoldEnded = { [weak self] in
            DispatchQueue.main.async { self?.onOutput?() }
        }
        terminal.onTitleChanged = { [weak self] title in self?.enqueueTitle(title) }
        terminal.onWorkingDirectoryChanged = { [weak self] path in
            guard Self.isLocalReport(path, hostNames: hostNames.union([Self.currentHostName()])) else {
                return
            }
            let resolved = Self.resolvedDirectory(path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.workingDirectory = resolved
                self.delegate?.sessionDidChangeWorkingDirectory(resolved)
            }
        }
        terminal.onBell = { [weak self] in self?.enqueueBell() }
        terminal.onClipboardWrite = { [weak self] text in
            DispatchQueue.main.async { self?.clipboard?.write(text) }
        }
    }

    private func enqueueBell() {
        titleLock.lock()
        let scheduled = bellPending
        bellPending = true
        titleLock.unlock()
        guard !scheduled else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.titleLock.lock()
            self.bellPending = false
            self.titleLock.unlock()
            self.delegate?.sessionDidRingBell()
        }
    }

    private func enqueueTitle(_ title: String) {
        titleLock.lock()
        let scheduled = pendingTitle != nil
        pendingTitle = title
        titleLock.unlock()
        guard !scheduled else { return }
        DispatchQueue.main.async { [weak self] in self?.deliverTitle() }
    }

    private func deliverTitle() {
        titleLock.lock()
        let title = pendingTitle
        pendingTitle = nil
        titleLock.unlock()
        guard let title else { return }
        delegate?.sessionDidChangeTitle(title)
    }

    static func isLocalReport(_ report: String, hostNames: Set<String>) -> Bool {
        guard let scheme = ["kitty-shell-cwd://", "file://"].first(where: { report.lowercased().hasPrefix($0) })
        else { return true }
        let host = report.dropFirst(scheme.count).prefix { $0 != "/" }
        guard !host.isEmpty else { return true }
        let name = shortName(String(host))
        return name == "localhost" || hostNames.contains { shortName($0) == name }
    }

    private static func currentHostName() -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        guard gethostname(&buffer, buffer.count - 1) == 0 else { return "localhost" }
        return String(cString: buffer)
    }

    private static func shortName(_ host: String) -> String {
        (host.split(separator: ".").first.map(String.init) ?? host).lowercased()
    }

    static func resolvedDirectory(_ path: String) -> String {
        if let raw = pathAfterHost(path, scheme: "kitty-shell-cwd://") { return raw }
        if let encoded = pathAfterHost(path, scheme: "file://") { return encoded.removingPercentEncoding ?? encoded }
        return path
    }

    private static func pathAfterHost(_ text: String, scheme: String) -> String? {
        guard text.count > scheme.count, text.prefix(scheme.count).lowercased() == scheme else { return nil }
        let rest = text.dropFirst(scheme.count)
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        return String(rest[slash...])
    }

    private static func loginShell() -> String? {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return nil }
        return String(cString: shell)
    }
}
