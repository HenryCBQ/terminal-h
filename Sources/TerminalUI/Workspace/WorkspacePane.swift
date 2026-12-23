import AppKit
import InterfaceKit
import TerminalEngine

protocol WorkspacePaneDelegate: AnyObject {
    func paneDidChange(_ pane: any WorkspacePane)
    func paneDidTerminate(_ pane: any WorkspacePane)
    func paneDidBecomeFocused(_ pane: any WorkspacePane)
    func pane(_ pane: any WorkspacePane, openFile url: URL, line: Int?, inNewTab: Bool)
    func pane(_ pane: any WorkspacePane, openFile url: URL, anchor: String?, inNewTab: Bool)
}

protocol WorkspacePane: NSView {
    var paneDelegate: WorkspacePaneDelegate? { get set }
    var title: String { get }
    var workingDirectory: String? { get }
    var runningProcessName: String? { get }
    var activity: ShellActivity { get }
    var shellProcessID: Int32? { get }
    var unsavedDocumentName: String? { get }
    func focus()
    func terminate()
    func applyTheme()
}

extension WorkspacePane {
    var activity: ShellActivity { ShellActivity() }
    var shellProcessID: Int32? { nil }
    var unsavedDocumentName: String? { nil }
}
