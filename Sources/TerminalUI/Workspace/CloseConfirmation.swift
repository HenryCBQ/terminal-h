import AppKit
import InterfaceKit
import TerminalCore

public enum CloseConfirmation {
    public static func confirmQuit(runningProcesses: [String], unsavedDocuments: [String] = []) -> Bool {
        if let unsaved = CloseWarning(unsavedDocuments: unsavedDocuments),
            alert(for: unsaved).runModal() != .alertFirstButtonReturn
        {
            return false
        }
        guard let warning = CloseWarning(scope: .application, runningProcesses: runningProcesses) else { return true }
        return alert(for: warning).runModal() == .alertFirstButtonReturn
    }

    static func confirmDiscard(documents: [String], in window: NSWindow?, then proceed: @escaping () -> Void) {
        guard let warning = CloseWarning(unsavedDocuments: documents) else {
            proceed()
            return
        }
        present(alert(for: warning), in: window, then: proceed)
    }

    static func confirm(
        _ scope: CloseScope, runningProcesses: [String], in window: NSWindow?, then proceed: @escaping () -> Void
    ) {
        guard let warning = CloseWarning(scope: scope, runningProcesses: runningProcesses) else {
            proceed()
            return
        }
        present(alert(for: warning), in: window, then: proceed)
    }

    private static func present(_ alert: NSAlert, in window: NSWindow?, then proceed: @escaping () -> Void) {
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
