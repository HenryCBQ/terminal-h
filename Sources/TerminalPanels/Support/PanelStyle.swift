import AppKit
import TerminalCore

extension NSColor {
    convenience init(panel color: HexColor, alpha: CGFloat = 1) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}

enum PanelStyle {
    static let inset: CGFloat = 12
    static var scale: CGFloat = 1
    static var rowFontSize: CGFloat { scaled(13) }
    static var secondaryFontSize: CGFloat { scaled(11.5) }
    static var captionFontSize: CGFloat { scaled(11) }
    static var titleFontSize: CGFloat { scaled(13.5) }
    static var iconSize: CGFloat { scaled(19) }

    static func scaled(_ points: CGFloat) -> CGFloat { (points * scale * 2).rounded() / 2 }
    static let cornerRadius: CGFloat = 6
    static let cardCornerRadius: CGFloat = 9
    static let selectionInset: CGFloat = 6

    static func font(_ size: CGFloat = rowFontSize, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func digits(_ size: CGFloat = rowFontSize, weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func label(_ text: String = "", font: NSFont = font()) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.lineBreakMode = .byTruncatingTail
        field.cell?.truncatesLastVisibleLine = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    static func appearance(for palette: ThemePalette) -> NSAppearance? {
        NSAppearance(named: palette.isLight ? .aqua : .darkAqua)
    }

    static func symbol(_ name: String, description: String, pointSize: CGFloat = 14) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: scaled(pointSize), weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(configuration)
    }

    static func iconButton(symbol name: String, toolTip: String, target: AnyObject?, action: Selector) -> NSButton {
        let button = HoverButton()
        button.image = symbol(name, description: toolTip)
        button.target = target
        button.action = action
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.toolTip = toolTip
        button.setAccessibilityLabel(toolTip)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    static func searchField(placeholder: String, target: AnyObject?, action: Selector) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = placeholder
        field.controlSize = .large
        field.font = font()
        field.sendsSearchStringImmediately = true
        field.target = target
        field.action = action
        field.focusRingType = .none
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    static func scrollView(for documentView: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = documentView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay
        scroll.translatesAutoresizingMaskIntoConstraints = false
        return scroll
    }

    static func configure(_ table: NSTableView, style: NSTableView.Style = .inset) {
        table.style = style
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.focusRingType = .none
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.usesAutomaticRowHeights = false
        table.gridStyleMask = []
    }

    @MainActor static func recolorVisibleRows(of table: NSTableView, palette: ThemePalette) {
        table.enumerateAvailableRowViews { rowView, _ in
            if let row = rowView as? PanelRowView { row.palette = palette }
            for index in 0..<rowView.numberOfColumns {
                (rowView.view(atColumn: index) as? PaletteApplying)?.apply(palette: palette)
            }
        }
    }
}

@MainActor
protocol PaletteApplying: AnyObject {
    func apply(palette: ThemePalette)
}

final class PanelRowView: NSTableRowView {
    var palette: ThemePalette = .midnight {
        didSet { needsDisplay = true }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = bounds.insetBy(dx: PanelStyle.selectionInset, dy: 1)
        NSColor(panel: palette.selection).setFill()
        NSBezierPath(roundedRect: rect, xRadius: PanelStyle.cornerRadius, yRadius: PanelStyle.cornerRadius).fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isGroupRowStyle else { return }
        NSColor(panel: palette.chrome).setFill()
        dirtyRect.fill()
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}
