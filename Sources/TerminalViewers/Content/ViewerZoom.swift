import CoreGraphics
import Foundation

public enum ViewerZoomStep: Equatable, Sendable {
    case zoomIn
    case zoomOut
    case reset
    case scale(CGFloat)
}

enum ViewerZoomMode: Equatable {
    case none
    case text
    case fitted
}

enum ViewerZoom {
    static let textDefaultsKey = "terminal-h.viewer.textZoom"
    static let textLevels: [CGFloat] = [0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    static let presets: [CGFloat] = [0.5, 0.75, 1, 1.25, 1.5, 2, 3]
    static let factor: CGFloat = 1.25
    private static let tolerance: CGFloat = 0.001

    static func textScale(after step: ViewerZoomStep, from current: CGFloat) -> CGFloat {
        switch step {
        case .zoomIn: return textLevels.first { $0 > current + tolerance } ?? current
        case .zoomOut: return textLevels.last { $0 < current - tolerance } ?? current
        case .reset: return 1
        case .scale(let value): return clampedText(value)
        }
    }

    static func fittedScale(after step: ViewerZoomStep, from current: CGFloat) -> CGFloat? {
        switch step {
        case .zoomIn: return current * factor
        case .zoomOut: return current / factor
        case .scale(let value): return value
        case .reset: return nil
        }
    }

    static func storedTextScale(in defaults: UserDefaults) -> CGFloat {
        let stored = CGFloat(defaults.double(forKey: textDefaultsKey))
        return stored > 0 ? clampedText(stored) : 1
    }

    private static func clampedText(_ value: CGFloat) -> CGFloat {
        min(max(value, textLevels.first ?? 1), textLevels.last ?? 1)
    }
}
