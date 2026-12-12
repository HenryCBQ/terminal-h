import AppKit

public protocol TerminalSurfaceDelegate: AnyObject {
    func terminalSurface(_ surface: TerminalSurface, didChangeTitle title: String)
    func terminalSurface(_ surface: TerminalSurface, didChangeWorkingDirectory path: String)
    func terminalSurfaceDidClose(_ surface: TerminalSurface)
    func terminalSurfaceDidFocus(_ surface: TerminalSurface)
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
    func focus()
    func insert(_ text: String)
    func submit()
    func perform(_ action: TerminalAction)
    func terminate()
}
