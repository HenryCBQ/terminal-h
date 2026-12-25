import Foundation

public final class CopyBlink {
    public static let phaseDuration: TimeInterval = 0.09
    public static let phaseCount = 4

    public private(set) var isLit = false
    public var onChange: (() -> Void)?
    private var generation = 0

    public init() {}

    public func start() {
        generation += 1
        show(phase: 0, of: generation)
    }

    private func show(phase: Int, of run: Int) {
        guard run == generation else { return }
        isLit = phase.isMultiple(of: 2) && phase < Self.phaseCount
        onChange?()
        guard phase + 1 < Self.phaseCount else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.phaseDuration) { [weak self] in
            self?.show(phase: phase + 1, of: run)
        }
    }
}
