import AppKit
import TerminalCore

public struct ShellActivity: Equatable, Sendable {
    public var isAtPrompt = false
    public var runningCommand: String?
    public var lastCommand: String?
    public var lastOutcome: CommandOutcome?
    public var lastDuration: TimeInterval?
    public var lastCommandID: Int?

    public init() {}
}

public protocol TerminalSurfaceDelegate: AnyObject {
    func terminalSurface(_ surface: TerminalSurface, didChangeTitle title: String)
    func terminalSurface(_ surface: TerminalSurface, didChangeWorkingDirectory path: String)
    func terminalSurface(_ surface: TerminalSurface, didChangeActivity activity: ShellActivity)
    func terminalSurface(_ surface: TerminalSurface, openFile url: URL, line: Int?)
    func terminalSurfaceDidClose(_ surface: TerminalSurface)
    func terminalSurfaceDidFocus(_ surface: TerminalSurface)
}

extension TerminalSurfaceDelegate {
    public func terminalSurface(_ surface: TerminalSurface, didChangeActivity activity: ShellActivity) {}

    public func terminalSurface(_ surface: TerminalSurface, openFile url: URL, line: Int?) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

public enum TerminalAction: Sendable {
    case increaseFontSize
    case decreaseFontSize
    case resetFontSize
    case clearScreen
    case copy
    case paste
    case selectAll
    case previousBlock
    case nextBlock
    case copyBlockOutput
    case copyBlockCommand
}

public protocol TerminalSurface: AnyObject {
    var view: NSView { get }
    var delegate: TerminalSurfaceDelegate? { get set }
    var runningProcessName: String? { get }
    var shellProcessID: Int32? { get }
    var activity: ShellActivity { get }
    var shellPrompt: String? { get }
    var isFocused: Bool { get }
    var keyInterceptor: ((NSEvent) -> Bool)? { get set }
    var inputEditorActive: Bool { get set }
    var onInputEditorRequest: (() -> Void)? { get set }
    var onInputEditorInsert: ((String) -> Void)? { get set }
    func focus()
    func execute(_ command: String)
    func insert(_ text: String)
    func submit()
    func sendControl(_ byte: UInt8)
    func perform(_ action: TerminalAction)
    func terminate()
    func find(_ needle: String)
    func findNext()
    func findPrevious()
    func endFind()
    var onFindStateChange: ((FindState) -> Void)? { get set }
}

public struct FindState: Equatable, Sendable {
    public var needle: String
    public var total: Int
    public var selected: Int?
    public var isSearching: Bool

    public init(needle: String = "", total: Int = 0, selected: Int? = nil, isSearching: Bool = false) {
        self.needle = needle
        self.total = total
        self.selected = selected
        self.isSearching = isSearching
    }
}
