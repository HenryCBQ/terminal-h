import AppKit
import InterfaceKit

extension VTSurfaceView: TerminalSessionDelegate {
    func sessionDidChangeTitle(_ title: String) {
        delegate?.terminalSurface(self, didChangeTitle: title)
    }

    func sessionDidChangeWorkingDirectory(_ path: String) {
        delegate?.terminalSurface(self, didChangeWorkingDirectory: path)
    }

    func sessionDidRingBell() {
        guard let window, !(NSApp.isActive && window.isKeyWindow) else { return }
        NSApp.requestUserAttention(.informationalRequest)
    }

    func sessionDidExit() {
        blinkTimer?.invalidate()
        frames.stop()
        delegate?.terminalSurfaceDidClose(self)
    }
}

final class PasteboardClipboard: SessionClipboard {
    func write(_ text: String) {
        NSPasteboard.general.put(text)
    }
}
