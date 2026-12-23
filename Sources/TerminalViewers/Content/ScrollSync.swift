import AppKit

final class ScrollSync {
    private let source: NSScrollView
    private let preview: NSScrollView
    private var observers: [NSObjectProtocol] = []
    private var isSyncing = false
    var isEnabled = false

    init(source: NSScrollView, preview: NSScrollView) {
        self.source = source
        self.preview = preview
        for scroll in [source, preview] {
            scroll.contentView.postsBoundsChangedNotifications = true
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
                ) { [weak self, weak scroll] _ in
                    MainActor.assumeIsolated { scroll.map { self?.follow($0) } }
                })
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func followSource() { follow(source) }

    func withoutSyncing(_ action: () -> Void) {
        isSyncing = true
        action()
        isSyncing = false
    }

    private func follow(_ origin: NSScrollView) {
        guard isEnabled, !isSyncing, let fraction = Self.fraction(of: origin) else { return }
        withoutSyncing { Self.scroll(origin === source ? preview : source, toFraction: fraction) }
    }

    private static func range(of scroll: NSScrollView) -> CGFloat {
        guard let document = scroll.documentView else { return 0 }
        return max(document.frame.height - scroll.contentView.bounds.height, 0)
    }

    private static func fraction(of scroll: NSScrollView) -> CGFloat? {
        let range = range(of: scroll)
        guard range > 0 else { return nil }
        return min(max(scroll.contentView.bounds.origin.y / range, 0), 1)
    }

    private static func scroll(_ scroll: NSScrollView, toFraction fraction: CGFloat) {
        let origin = NSPoint(x: scroll.contentView.bounds.origin.x, y: range(of: scroll) * fraction)
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
