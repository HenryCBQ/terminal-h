import AppKit
import TerminalEngine

protocol TerminalPaneDelegate: AnyObject {
    func paneDidUpdateTitle(_ pane: TerminalPane)
    func paneDidTerminate(_ pane: TerminalPane)
    func paneDidBecomeFocused(_ pane: TerminalPane)
}

final class TerminalPane: NSView, TerminalSurfaceDelegate {
    private static let defaultTitle = "terminal-h"

    weak var delegate: TerminalPaneDelegate?
    private let surface: TerminalSurface
    private(set) var title = TerminalPane.defaultTitle
    private(set) var workingDirectory: String?

    init(surface: TerminalSurface, workingDirectory: String?) {
        self.surface = surface
        self.workingDirectory = workingDirectory
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = AppTheme.background.cgColor
        surface.delegate = self
        let content = surface.view
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func focus() { surface.focus() }
    func type(_ text: String) { surface.insert(text) }

    func run(_ text: String) {
        surface.insert(text)
        surface.submit()
    }

    func perform(_ action: TerminalAction) { surface.perform(action) }
    func terminate() { surface.terminate() }

    func terminalSurface(_ surface: TerminalSurface, didChangeTitle title: String) {
        self.title = title.isEmpty ? Self.defaultTitle : title
        delegate?.paneDidUpdateTitle(self)
    }

    func terminalSurface(_ surface: TerminalSurface, didChangeWorkingDirectory path: String) {
        workingDirectory = path
    }

    func terminalSurfaceDidClose(_ surface: TerminalSurface) { delegate?.paneDidTerminate(self) }
    func terminalSurfaceDidFocus(_ surface: TerminalSurface) { delegate?.paneDidBecomeFocused(self) }
}
