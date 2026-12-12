import AppKit

protocol WorkspacePaneDelegate: AnyObject {
    func paneDidChange(_ pane: any WorkspacePane)
    func paneDidTerminate(_ pane: any WorkspacePane)
    func paneDidBecomeFocused(_ pane: any WorkspacePane)
}

protocol WorkspacePane: NSView {
    var paneDelegate: WorkspacePaneDelegate? { get set }
    var title: String { get }
    var workingDirectory: String? { get }
    var runningProcessName: String? { get }
    func focus()
    func terminate()
}
