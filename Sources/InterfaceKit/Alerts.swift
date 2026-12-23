import AppKit

extension NSAlert {
    public func present(in window: NSWindow?, then handle: @escaping (NSApplication.ModalResponse) -> Void = { _ in }) {
        if let window {
            beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(runModal())
        }
    }
}

extension NSAlert {
    public struct Prompt {
        public let title: String
        public let detail: String
        public let initial: String
        public let accept: String
        public let cancel: String
        public let width: CGFloat

        public init(
            title: String, detail: String = "", initial: String, accept: String, cancel: String, width: CGFloat
        ) {
            self.title = title
            self.detail = detail
            self.initial = initial
            self.accept = accept
            self.cancel = cancel
            self.width = width
        }
    }

    private static let promptFieldHeight: CGFloat = 24

    public static func ask(_ prompt: Prompt, in window: NSWindow, then answer: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt.title
        alert.informativeText = prompt.detail
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: prompt.width, height: promptFieldHeight))
        field.stringValue = prompt.initial
        alert.accessoryView = field
        alert.addButton(withTitle: prompt.accept)
        alert.addButton(withTitle: prompt.cancel)
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { answer(field.stringValue) }
        }
    }
}
