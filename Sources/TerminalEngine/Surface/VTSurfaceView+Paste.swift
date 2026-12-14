import AppKit

extension VTSurfaceView {
    enum PasteCopy {
        static let title = "¿Pegar varias líneas?"
        static let message = "El programa no protege el pegado: cada línea se ejecutará como un comando."
        static let confirm = "Pegar"
        static let cancel = "Cancelar"
    }

    func pasteFromUser(_ text: String) { session.pasteFromUser(text) }

    func confirmUnsafePaste(_ text: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = PasteCopy.title
        alert.informativeText = PasteCopy.message
        alert.addButton(withTitle: PasteCopy.confirm)
        alert.addButton(withTitle: PasteCopy.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
