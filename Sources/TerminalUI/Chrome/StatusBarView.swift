import AppKit
import TerminalCore
import TerminalEngine

struct StatusInfo: Equatable {
    var directory: String?
    var branch: String?
    var activity = ShellActivity()
    var paneKind = ""
}

final class StatusBarView: NSView {
    static var height: CGFloat { AppTheme.size(22) }

    private var info = StatusInfo()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyTheme()
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme() {
        layer?.backgroundColor = AppTheme.chrome.cgColor
        needsDisplay = true
    }

    func update(_ newInfo: StatusInfo) {
        guard newInfo != info else { return }
        info = newInfo
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        AppTheme.divider.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        var x: CGFloat = 12
        if let directory = info.directory {
            x = drawItem(symbol: "folder", text: directory, color: AppTheme.muted, at: x) + 14
        }
        if let branch = info.branch {
            x = drawItem(symbol: "arrow.triangle.branch", text: branch, color: AppTheme.muted, at: x) + 14
        }
        if !info.paneKind.isEmpty { _ = drawItem(symbol: nil, text: info.paneKind, color: AppTheme.muted, at: x) }
        guard let summary = Self.summary(of: info.activity) else { return }
        let text = Self.attributed(summary.text, color: summary.color)
        let width = text.size().width + (summary.symbol == nil ? 0 : 16)
        _ = drawItem(symbol: summary.symbol, text: summary.text, color: summary.color, at: bounds.width - 12 - width)
    }

    private func drawItem(symbol: String?, text: String, color: NSColor, at start: CGFloat) -> CGFloat {
        var x = start
        if let symbol,
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: AppTheme.size(11.5), weight: .medium))
        {
            let tinted = image.tinted(color)
            tinted.draw(
                in: NSRect(
                    x: x, y: (bounds.height - tinted.size.height) / 2, width: tinted.size.width,
                    height: tinted.size.height))
            x += tinted.size.width + 5
        }
        let string = Self.attributed(text, color: color)
        let size = string.size()
        string.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
        return x + size.width
    }

    private static func attributed(_ text: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: AppTheme.size(11), weight: .regular),
                .foregroundColor: color,
            ])
    }

    static func summary(of activity: ShellActivity) -> (symbol: String?, text: String, color: NSColor)? {
        if let running = activity.runningCommand, !running.isEmpty {
            return ("circle.dotted", "En curso: \(TabLabel.program(in: running) ?? running)", AppTheme.accent)
        }
        guard let outcome = activity.lastOutcome else { return nil }
        let duration = activity.lastDuration.map { " · " + CommandDuration.text($0) } ?? ""
        switch outcome {
        case .succeeded: return ("checkmark.circle", "Correcto" + duration, AppTheme.success)
        case .failed(let code): return ("xmark.circle", "Falló con código \(code)" + duration, AppTheme.danger)
        case .interrupted: return ("stop.circle", "Interrumpido" + duration, AppTheme.muted)
        case .running, .unknown: return nil
        }
    }
}
