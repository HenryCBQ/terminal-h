import AppKit
import TerminalCore

public enum CloseConfirmation {
    public static func confirmQuit(runningProcesses: [String]) -> Bool {
        guard let warning = CloseWarning(scope: .application, runningProcesses: runningProcesses) else { return true }
        return alert(for: warning).runModal() == .alertFirstButtonReturn
    }

    static func confirm(
        _ scope: CloseScope, runningProcesses: [String], in window: NSWindow?, then proceed: @escaping () -> Void
    ) {
        guard let warning = CloseWarning(scope: scope, runningProcesses: runningProcesses) else {
            proceed()
            return
        }
        let alert = alert(for: warning)
        guard let window else {
            if alert.runModal() == .alertFirstButtonReturn { proceed() }
            return
        }
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { proceed() }
        }
    }

    private static func alert(for warning: CloseWarning) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = warning.title
        alert.informativeText = warning.detail
        alert.addButton(withTitle: warning.confirmTitle).hasDestructiveAction = true
        alert.addButton(withTitle: CloseWarning.cancelTitle)
        return alert
    }
}
