import AppKit
import InterfaceKit

final class FilesOutlineView: NSOutlineView {
    var onKey: ((NSEvent) -> Bool)?
    var onCommandClick: ((Int) -> Bool)?

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.command), row >= 0 {
            select(row: row, scrolling: false)
            if event.clickCount > 1 || onCommandClick?(row) == true { return }
        }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}
