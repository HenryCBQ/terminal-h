import Foundation

public enum CommandOutcome: Equatable, Sendable {
    case running
    case succeeded
    case failed(Int32)
    case interrupted
    case unknown

    private static let interruptExitCode: Int32 = 130

    public init(finished: Bool, exitCode: Int32?) {
        guard finished else {
            self = .running
            return
        }
        switch exitCode {
        case .none: self = .unknown
        case .some(0): self = .succeeded
        case .some(Self.interruptExitCode): self = .interrupted
        case .some(let code): self = .failed(code)
        }
    }
}

public enum CommandDuration {
    private static let minimumShown: TimeInterval = 0.5

    public static func shouldShow(_ seconds: TimeInterval, outcome: CommandOutcome) -> Bool {
        switch outcome {
        case .failed, .interrupted: return true
        default: return seconds >= minimumShown
        }
    }

    public static func text(_ seconds: TimeInterval) -> String {
        let value = max(seconds, 0)
        let milliseconds = Int((value * 1000).rounded())
        if milliseconds < 1000 { return "\(milliseconds) ms" }
        if value < 60 {
            let tenths = Int((value * 10).rounded())
            if tenths >= 600 { return "1 min 00 s" }
            return "\(tenths / 10),\(tenths % 10) s"
        }
        let total = Int(value.rounded())
        if total < 3600 { return "\(total / 60) min \(twoDigits(total % 60)) s" }
        return "\(total / 3600) h \(twoDigits(total % 3600 / 60)) min"
    }

    public static func badge(seconds: TimeInterval?, outcome: CommandOutcome) -> String? {
        var parts: [String] = []
        switch outcome {
        case .failed(let code): parts.append("✗ \(code)")
        case .interrupted: parts.append("interrumpido")
        default: break
        }
        if let seconds, shouldShow(seconds, outcome: outcome) { parts.append(text(seconds)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
