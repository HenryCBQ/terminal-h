import AppKit

extension NSPasteboard {
    public func put(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}
