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

    private enum Layout {
        static let margin: CGFloat = 12
        static let gap: CGFloat = 14
        static let symbolAllowance: CGFloat = 16
        static let symbolSpacing: CGFloat = 5
        static let minimumItemWidth: CGFloat = 24
    }

    private enum Copy {
        static let label = "Barra de estado"
    }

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

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }

    override func accessibilityLabel() -> String? { Copy.label }

    override func accessibilityValue() -> Any? {
        [
            info.directory, info.branch, info.paneKind.isEmpty ? nil : info.paneKind,
            Self.summary(of: info.activity)?.text,
        ]
        .compactMap { $0 }.joined(separator: ", ")
    }

    override func draw(_ dirtyRect: NSRect) {
        AppTheme.divider.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        var limit = bounds.width - Layout.margin
        if let summary = Self.summary(of: info.activity) {
            let text = Self.attributed(summary.text, color: summary.color)
            let width = text.size().width + (summary.symbol == nil ? 0 : Layout.symbolAllowance)
            let start = max(bounds.width - Layout.margin - width, Layout.margin)
            _ = drawItem(symbol: summary.symbol, text: summary.text, color: summary.color, at: start, limit: limit)
            limit = start - Layout.gap
        }
        var x = Layout.margin
        if let directory = info.directory {
            x = drawItem(symbol: "folder", text: directory, color: AppTheme.muted, at: x, limit: limit) + Layout.gap
        }
        if let branch = info.branch {
            x =
                drawItem(symbol: "arrow.triangle.branch", text: branch, color: AppTheme.muted, at: x, limit: limit)
                + Layout.gap
        }
        if !info.paneKind.isEmpty {
            _ = drawItem(symbol: nil, text: info.paneKind, color: AppTheme.muted, at: x, limit: limit)
        }
    }

    private func drawItem(symbol: String?, text: String, color: NSColor, at start: CGFloat, limit: CGFloat)
        -> CGFloat
    {
        var x = start
        guard limit - x > Layout.minimumItemWidth else { return x }
        if let symbol,
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: AppTheme.size(11.5), weight: .medium))
        {
            let tinted = image.tinted(color)
            tinted.draw(
                in: NSRect(
                    x: x, y: (bounds.height - tinted.size.height) / 2, width: tinted.size.width,
                    height: tinted.size.height))
            x += tinted.size.width + Layout.symbolSpacing
        }
        let string = Self.attributed(text, color: color)
        let size = string.size()
        let width = min(size.width.rounded(.up), max(limit - x, 0))
        string.draw(
            with: NSRect(x: x, y: (bounds.height - size.height) / 2, width: width, height: size.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        return x + width
    }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        return style
    }()

    private static func attributed(_ text: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: AppTheme.size(11), weight: .regular),
                .foregroundColor: color,
                .paragraphStyle: truncating,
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
