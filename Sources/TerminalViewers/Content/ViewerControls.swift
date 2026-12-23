import AppKit

enum ViewerControls {
    static let fontSize: CGFloat = 12
    static let controlSize = NSControl.ControlSize.regular

    static func label(_ text: String = "") -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    static func button(_ title: String, target: AnyObject, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .push
        button.controlSize = controlSize
        button.font = .systemFont(ofSize: fontSize)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    static func segmented(_ labels: [String], target: AnyObject, action: Selector) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: target, action: action)
        control.controlSize = controlSize
        control.font = .systemFont(ofSize: fontSize)
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    static func fill(_ container: NSView, with child: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        child.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            child.topAnchor.constraint(equalTo: container.topAnchor),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
