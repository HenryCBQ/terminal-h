import AppKit
import TerminalCore

public final class SidebarViewController: NSViewController {
    public static let width: CGFloat = 240
    public static let minimumWidth: CGFloat = 180
    public static let maximumWidth: CGFloat = 420

    enum Layout {
        static let inset: CGFloat = 14
        static let topInset: CGFloat = 12
        static let sectionSpacing: CGFloat = 18
        static let rowSpacing: CGFloat = 4
        static let headerSize: CGFloat = 10.5
        static let labelSize: CGFloat = 11
        static let valueSize: CGFloat = 12.5
    }

    enum Copy {
        static let activePane = "PANEL ACTIVO"
        static let folder = "Carpeta"
        static let process = "Proceso"
        static let idle = "Shell en espera"
        static let unknown = "—"
        static let upcoming = "Aquí llegarán el explorador de archivos y la salud del sistema."
    }

    private let palette: ThemePalette
    private let folderValue = SidebarViewController.valueLabel()
    private let processValue = SidebarViewController.valueLabel()
    public private(set) var context = SidebarContext.empty

    public init(palette: ThemePalette) {
        self.palette = palette
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        let root = NSView()
        let header = Self.label(Copy.activePane, size: Layout.headerSize, weight: .semibold)
        header.textColor = NSColor(sidebar: palette.muted)
        let upcoming = Self.label(Copy.upcoming, size: Layout.labelSize, weight: .regular)
        upcoming.textColor = NSColor(sidebar: palette.muted)
        upcoming.maximumNumberOfLines = 0
        upcoming.lineBreakMode = .byWordWrapping

        let stack = NSStackView(views: [
            header,
            row(Copy.folder, value: folderValue),
            row(Copy.process, value: processValue),
            upcoming,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Layout.sectionSpacing
        stack.setCustomSpacing(Layout.sectionSpacing / 2, after: header)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Layout.inset),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -Layout.inset),
            stack.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: Layout.topInset),
            upcoming.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        view = root
        render()
    }

    public func update(_ newContext: SidebarContext) {
        guard newContext != context else { return }
        context = newContext
        if isViewLoaded { render() }
    }

    private func render() {
        let folder = context.workingDirectory.map { ($0 as NSString).abbreviatingWithTildeInPath }
        folderValue.stringValue = folder ?? Copy.unknown
        folderValue.toolTip = context.workingDirectory
        processValue.stringValue = context.runningProcess ?? Copy.idle
        processValue.textColor = NSColor(sidebar: context.runningProcess == nil ? palette.muted : palette.foreground)
    }

    private func row(_ title: String, value: NSTextField) -> NSView {
        let caption = Self.label(title, size: Layout.labelSize, weight: .medium)
        caption.textColor = NSColor(sidebar: palette.muted)
        value.textColor = NSColor(sidebar: palette.foreground)
        let stack = NSStackView(views: [caption, value])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Layout.rowSpacing
        return stack
    }

    private static func valueLabel() -> NSTextField {
        let field = label("", size: Layout.valueSize, weight: .regular)
        field.lineBreakMode = .byTruncatingMiddle
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }
}

extension NSColor {
    fileprivate convenience init(sidebar color: HexColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}
