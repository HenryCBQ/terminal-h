import AppKit

final class LoadingViewer: NSObject, ViewerContent {
    let view = NSView()
    private let spinner = NSProgressIndicator()

    init(theme: ViewerTheme) {
        super.init()
        view.wantsLayer = true
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        spinner.startAnimation(nil)
        apply(theme: theme)
    }

    var kindDescription: String { ViewerCopy.loading }

    var focusView: NSView? { nil }

    func reloadTask(from url: URL) -> ViewerReload {
        { {} }
    }

    func apply(theme: ViewerTheme) {
        view.layer?.backgroundColor = theme.background.cgColor
    }
}
