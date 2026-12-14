import Foundation

@MainActor
final class SharedSampler<Source: AnyObject, Value> {
    struct Schedule {
        let firstDelay: TimeInterval
        let interval: TimeInterval
        let tolerance: TimeInterval
    }

    private struct Subscriber {
        weak var owner: AnyObject?
        let handler: (Value) -> Void
    }

    private let queue: DispatchQueue
    private let schedule: Schedule
    private let makeSource: () -> Source
    private let sample: (Source) -> Value
    private var subscribers: [ObjectIdentifier: Subscriber] = [:]
    private var source: Source?
    private var timer: Timer?
    private var isSampling = false
    private var generation = 0
    private(set) var latest: Value?

    init(
        label: String, schedule: Schedule, makeSource: @escaping () -> Source,
        sample: @escaping (Source) -> Value
    ) {
        queue = DispatchQueue(label: label, qos: .utility)
        self.schedule = schedule
        self.makeSource = makeSource
        self.sample = sample
    }

    var isRunning: Bool { source != nil }

    func subscribe(_ owner: AnyObject, handler: @escaping (Value) -> Void) {
        pruneReleasedOwners()
        subscribers[ObjectIdentifier(owner)] = Subscriber(owner: owner, handler: handler)
        if source == nil {
            start()
        } else if let latest {
            handler(latest)
        }
    }

    func unsubscribe(_ owner: AnyObject) {
        subscribers.removeValue(forKey: ObjectIdentifier(owner))
        pruneReleasedOwners()
        if subscribers.isEmpty { stop() }
    }

    func sampleNow(preparing prepare: ((Source) -> Void)? = nil) {
        guard let source else { return }
        if let prepare { queue.async { prepare(source) } }
        guard !isSampling else { return }
        isSampling = true
        let token = generation
        let sample = sample
        queue.async { [weak self] in
            let value = sample(source)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.deliver(value, token: token) }
            }
        }
    }

    private func start() {
        generation += 1
        isSampling = false
        latest = nil
        source = makeSource()
        sampleNow()
        install(after: schedule.firstDelay, repeats: false)
    }

    private func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        source = nil
        latest = nil
        isSampling = false
    }

    private func install(after delay: TimeInterval, repeats: Bool) {
        let timer = Timer(timeInterval: delay, repeats: repeats) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(repeating: repeats) }
        }
        timer.tolerance = schedule.tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick(repeating: Bool) {
        pruneReleasedOwners()
        guard !subscribers.isEmpty else {
            stop()
            return
        }
        sampleNow()
        if !repeating { install(after: schedule.interval, repeats: true) }
    }

    private func deliver(_ value: Value, token: Int) {
        guard token == generation else { return }
        isSampling = false
        latest = value
        pruneReleasedOwners()
        subscribers.values.forEach { $0.handler(value) }
    }

    private func pruneReleasedOwners() {
        subscribers = subscribers.filter { $0.value.owner != nil }
    }
}
