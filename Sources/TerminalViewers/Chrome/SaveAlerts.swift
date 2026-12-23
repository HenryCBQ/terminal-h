import AppKit
import InterfaceKit

enum SaveAlerts {
    static func confirmOverwrite() -> Bool {
        confirm(
            title: ViewerCopy.overwriteTitle, detail: ViewerCopy.overwriteMessage, accept: ViewerCopy.overwrite)
    }

    static func confirmUTF8(_ error: UnrepresentableTextError) -> Bool {
        confirm(
            title: ViewerCopy.encodingTitle, detail: error.errorDescription ?? "", accept: ViewerCopy.saveAsUTF8)
    }

    static func present(_ error: Error, in window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = ViewerCopy.saveFailedTitle
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: ViewerCopy.ok)
        alert.present(in: window)
    }

    private static func confirm(title: String, detail: String, accept: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: accept)
        alert.addButton(withTitle: ViewerCopy.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
