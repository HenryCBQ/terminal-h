import AppKit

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
        for child in [pane, newPane] as [NSView] {
            child.autoresizingMask = [.width, .height]
            split.addSubview(child)
        }
        split.adjustSubviews()
        layoutSubtreeIfNeeded()
        let length = split.isVertical ? split.bounds.width : split.bounds.height
        split.setPosition(length / 2, ofDividerAt: 0)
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
