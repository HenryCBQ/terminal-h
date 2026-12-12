import AppKit
import TerminalCore

struct SidebarActions {
    var openFile: (URL) -> Void
    var insertText: (String) -> Void
    var changeDirectory: (String) -> Void
}

@MainActor
protocol SidebarPanel: AnyObject {
    func apply(palette: ThemePalette)
    func update(_ context: SidebarContext)
    func setActive(_ active: Bool)
}

typealias SidebarPanelController = NSViewController & SidebarPanel
