import AppKit
import TerminalCore

typealias ViewerReload = () throws -> () -> Void

protocol ViewerHost: AnyObject {
    func contentStateDidChange()
    func zoomDidChange()
    func setBanner(_ model: BannerModel?, slot: BannerSlot)
    func reloadFromDisk()
    func saveRequested()
    func openLinkedFile(_ url: URL, anchor: String?, inNewTab: Bool)
}

protocol ViewerContent: AnyObject {
    var view: NSView { get }
    var accessoryViews: [NSView] { get }
    var kindDescription: String { get }
    var hasUnsavedChanges: Bool { get }
    var isEditable: Bool { get }
    var focusView: NSView? { get }
    func serializedData() throws -> Data
    func didSave()
    func useUTF8Encoding()
    func reloadTask(from url: URL) -> ViewerReload
    func reveal(line: Int?)
    func reveal(anchor: String)
    func apply(theme: ViewerTheme)
    func performFind(_ action: NSTextFinder.Action) -> Bool
    var zoomMode: ViewerZoomMode { get }
    var zoomScale: CGFloat { get }
    func zoom(_ step: ViewerZoomStep)
}

extension ViewerContent {
    var accessoryViews: [NSView] { [] }
    var hasUnsavedChanges: Bool { false }
    var isEditable: Bool { false }
    func serializedData() throws -> Data { Data() }
    func didSave() {}
    func useUTF8Encoding() {}
    func reveal(line: Int?) {}
    func reveal(anchor: String) {}
    var zoomMode: ViewerZoomMode { .none }
    var zoomScale: CGFloat { 1 }
    func zoom(_ step: ViewerZoomStep) {}

    func performFind(_ action: NSTextFinder.Action) -> Bool {
        guard let textView = focusView as? NSTextView else { return false }
        if action == .showReplaceInterface && !textView.isEditable { return false }
        textView.window?.makeFirstResponder(textView)
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
        return true
    }
}

struct ViewerError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

struct UnrepresentableTextError: LocalizedError {
    let encoding: TextEncoding

    var errorDescription: String? { ViewerCopy.unrepresentableText(encoding) }
}

enum FindKeyEquivalent {
    static func handle(_ event: NSEvent, in textView: NSTextView) -> Bool {
        guard textView.window?.firstResponder === textView else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        let action: NSTextFinder.Action
        switch (flags, key) {
        case (.command, "f"): action = .showFindInterface
        case (.command, "g"): action = .nextMatch
        case ([.command, .shift], "g"): action = .previousMatch
        case ([.command, .option], "f"): action = .showReplaceInterface
        default: return false
        }
        if action == .showReplaceInterface && !textView.isEditable { return false }
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
        return true
    }
}
