import Foundation

public struct ShellQuoteTracker: Sendable {
    public enum Context: Sendable {
        case none
        case single
        case double
        case ansiC
    }

    private struct Frame {
        var context: Context
        let closer: Unicode.Scalar?
    }

    private var frames = [Frame(context: .none, closer: nil)]
    private var escaped = false
    private var afterDollar = false

    public init() {}

    public var context: Context { frames[frames.count - 1].context }

    public mutating func advance(over text: String) {
        for scalar in text.unicodeScalars {
            advance(over: scalar)
        }
    }

    private mutating func advance(over scalar: Unicode.Scalar) {
        let followsDollar = afterDollar
        afterDollar = false
        if escaped {
            escaped = false
            return
        }
        switch context {
        case .single:
            if scalar == "'" { setContext(.none) }
        case .ansiC:
            if scalar == "\\" {
                escaped = true
            } else if scalar == "'" {
                setContext(.none)
            }
        case .double:
            switch scalar {
            case "\\": escaped = true
            case "\"": setContext(.none)
            case "$": afterDollar = true
            case "(" where followsDollar: open(closedBy: ")")
            case "`": toggleBackticks()
            default: break
            }
        case .none:
            switch scalar {
            case "\\": escaped = true
            case "'": setContext(followsDollar ? .ansiC : .single)
            case "\"": setContext(.double)
            case "$": afterDollar = true
            case "(": open(closedBy: ")")
            case "`": toggleBackticks()
            case ")" where frames.count > 1 && frames[frames.count - 1].closer == ")": frames.removeLast()
            default: break
            }
        }
    }

    private mutating func setContext(_ context: Context) {
        frames[frames.count - 1].context = context
    }

    private mutating func open(closedBy closer: Unicode.Scalar) {
        frames.append(Frame(context: .none, closer: closer))
    }

    private mutating func toggleBackticks() {
        if frames.count > 1, frames[frames.count - 1].closer == "`", context == .none {
            frames.removeLast()
        } else {
            open(closedBy: "`")
        }
    }
}
