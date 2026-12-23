import AppKit

final class VTFrameScheduler: NSObject {
    private static let idleFramesBeforePause = 4
    private static let backgroundInterval: TimeInterval = 0.25

    var onFrame: (() -> Void)?
    var onBackgroundFrame: (() -> Void)?
    private weak var view: NSView?
    private var displayLink: CADisplayLink?
    private var idleFrames = 0
    private var backgroundFrameScheduled = false
    private let lock = NSLock()
    private var isPending = false

    func attach(to view: NSView) {
        stop()
        self.view = view
        guard view.window != nil else { return }
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    func request() {
        guard !exchangePending(true) else { return }
        if Thread.isMainThread {
            wake()
        } else {
            DispatchQueue.main.async { [weak self] in self?.wake() }
        }
    }

    func requestNow() {
        _ = exchangePending(true)
        wake()
    }

    func wake() {
        if let displayLink {
            idleFrames = 0
            displayLink.isPaused = false
        } else if view?.window == nil {
            scheduleBackgroundFrame()
        } else {
            tick()
        }
    }

    @objc private func tick() {
        guard exchangePending(false) else {
            idleFrames += 1
            if idleFrames >= Self.idleFramesBeforePause { displayLink?.isPaused = true }
            return
        }
        idleFrames = 0
        onFrame?()
    }

    private func scheduleBackgroundFrame() {
        guard !backgroundFrameScheduled else { return }
        backgroundFrameScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.backgroundInterval) { [weak self] in
            guard let self else { return }
            self.backgroundFrameScheduled = false
            guard self.view?.window == nil else { return }
            _ = self.exchangePending(false)
            self.onBackgroundFrame?()
        }
    }

    private func exchangePending(_ value: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let previous = isPending
        isPending = value
        return previous
    }
}
