import AppKit
import InterfaceKit

public enum SplitDirection: Sendable {
    case right
    case down
}

final class ThinSplitView: NSSplitView {
    override var dividerColor: NSColor { AppTheme.divider }
    override var dividerThickness: CGFloat { 1 }
}

final class PaneContainer: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = AppTheme.background.cgColor
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.background.cgColor
        var stack: [NSView] = subviews
        while let view = stack.popLast() {
            if let split = view as? NSSplitView { split.needsDisplay = true }
            if !(view is any WorkspacePane) { stack.append(contentsOf: view.subviews) }
        }
    }

    func setRoot(_ view: NSView) {
        subviews.forEach { $0.removeFromSuperview() }
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }

    var panes: [any WorkspacePane] {
        var result: [any WorkspacePane] = []
        func collect(_ view: NSView) {
            if let pane = view as? any WorkspacePane {
                result.append(pane)
            } else {
                view.subviews.forEach(collect)
            }
        }
        subviews.forEach(collect)
        return result
    }

    func replace(_ pane: any WorkspacePane, with newPane: any WorkspacePane) {
        guard let parent = pane.superview else { return }
        guard parent !== self else {
            setRoot(newPane)
            return
        }
        newPane.frame = pane.frame
        newPane.autoresizingMask = [.width, .height]
        parent.replaceSubview(pane, with: newPane)
    }

    func copyLayout(of source: PaneContainer, makePane: (any WorkspacePane) -> any WorkspacePane) {
        frame = source.frame
        guard let root = source.subviews.first else { return }
        setRoot(Self.copy(of: root, makePane: makePane))
    }

    private static func copy(of view: NSView, makePane: (any WorkspacePane) -> any WorkspacePane) -> NSView {
        let result: NSView
        if let pane = view as? any WorkspacePane {
            result = makePane(pane)
        } else {
            let split = ThinSplitView(frame: view.frame)
            split.isVertical = (view as? NSSplitView)?.isVertical ?? true
            split.dividerStyle = .thin
            for child in view.subviews {
                split.addSubview(copy(of: child, makePane: makePane))
                split.setHoldingPriority(holdingPriority, forSubviewAt: split.subviews.count - 1)
            }
            result = split
        }
        result.frame = view.frame
        result.autoresizingMask = [.width, .height]
        return result
    }

    func split(_ pane: any WorkspacePane, direction: SplitDirection, adding newPane: any WorkspacePane) {
        guard let parent = pane.superview else { return }
        let split = ThinSplitView()
        split.isVertical = direction == .right
        split.dividerStyle = .thin
        if parent === self {
            setRoot(split)
            pane.removeFromSuperview()
        } else {
            split.frame = pane.frame
            split.autoresizingMask = [.width, .height]
            parent.replaceSubview(pane, with: split)
        }
        let halves = Self.halves(of: split.bounds, vertical: split.isVertical, divider: split.dividerThickness)
        for (child, frame) in zip([pane, newPane] as [NSView], halves) {
            child.frame = frame
            child.autoresizingMask = [.width, .height]
            split.addSubview(child)
            split.setHoldingPriority(Self.holdingPriority, forSubviewAt: split.subviews.count - 1)
        }
        split.adjustSubviews()
        layoutSubtreeIfNeeded()
        let length = split.isVertical ? split.bounds.width : split.bounds.height
        split.setPosition(length / 2, ofDividerAt: 0)
        DispatchQueue.main.async { [weak split] in
            guard let split, split.subviews.count == 2 else { return }
            let length = split.isVertical ? split.bounds.width : split.bounds.height
            split.setPosition(length / 2, ofDividerAt: 0)
        }
    }

    static let holdingPriority = NSLayoutConstraint.Priority(rawValue: 760)

    static func halves(of bounds: NSRect, vertical: Bool, divider: CGFloat) -> [NSRect] {
        if vertical {
            let first = ((bounds.width - divider) / 2).rounded(.down)
            return [
                NSRect(x: 0, y: 0, width: first, height: bounds.height),
                NSRect(x: first + divider, y: 0, width: bounds.width - first - divider, height: bounds.height),
            ]
        }
        let first = ((bounds.height - divider) / 2).rounded(.down)
        return [
            NSRect(x: 0, y: 0, width: bounds.width, height: first),
            NSRect(x: 0, y: first + divider, width: bounds.width, height: bounds.height - first - divider),
        ]
    }

    @discardableResult
    func remove(_ pane: any WorkspacePane) -> Bool {
        guard let parent = pane.superview else { return panes.isEmpty }
        pane.removeFromSuperview()
        guard let split = parent as? NSSplitView, split.subviews.count == 1, let survivor = split.subviews.first,
            let grandparent = split.superview
        else { return panes.isEmpty }
        survivor.removeFromSuperview()
        if grandparent === self {
            setRoot(survivor)
        } else {
            survivor.frame = split.frame
            survivor.autoresizingMask = [.width, .height]
            grandparent.replaceSubview(split, with: survivor)
        }
        return panes.isEmpty
    }
}
