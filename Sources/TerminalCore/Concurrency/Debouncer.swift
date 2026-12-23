import Foundation

public final class Debouncer {
    private let queue: DispatchQueue
    private var pending: DispatchWorkItem?

    public init(queue: DispatchQueue = .main) {
        self.queue = queue
    }

    deinit {
        pending?.cancel()
    }

    public func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) {
        pending?.cancel()
        let work = DispatchWorkItem(block: action)
        pending = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public func cancel() {
        pending?.cancel()
        pending = nil
    }
}
