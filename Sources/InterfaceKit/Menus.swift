import AppKit

public final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    public init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    public required init(coder: NSCoder) { fatalError("ActionMenuItem is never decoded") }

    @objc private func run() { handler() }
}

extension NSMenu {
    @discardableResult
    public func add(_ title: String, handler: @escaping () -> Void) -> NSMenuItem {
        let item = ActionMenuItem(title, handler: handler)
        addItem(item)
        return item
    }

    @discardableResult
    public func addLabel(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
        return item
    }
}
