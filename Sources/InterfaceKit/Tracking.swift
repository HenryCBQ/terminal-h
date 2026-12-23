import AppKit

extension NSView {
    public func trackPointer(_ options: NSTrackingArea.Options) {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(rect: bounds, options: options.union([.mouseEnteredAndExited, .inVisibleRect]), owner: self))
    }
}
