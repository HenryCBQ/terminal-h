import AppKit

public struct ExternalFiles {
    public var defaultApp: (URL) -> URL?
    public var open: (URL) -> Void
    public var reveal: (URL) -> Void

    public init(
        defaultApp: @escaping (URL) -> URL?, open: @escaping (URL) -> Void, reveal: @escaping (URL) -> Void
    ) {
        self.defaultApp = defaultApp
        self.open = open
        self.reveal = reveal
    }

    public static let system = ExternalFiles(
        defaultApp: { NSWorkspace.shared.urlForApplication(toOpen: $0) },
        open: { if !NSWorkspace.shared.open($0) { NSSound.beep() } },
        reveal: { NSWorkspace.shared.activateFileViewerSelecting([$0]) })

    func canOpen(_ url: URL) -> Bool {
        !LaunchSafety.mustRevealInsteadOfOpening(url) && hasOtherApp(for: url)
    }

    func openSafely(_ url: URL) {
        if canOpen(url) { open(url.resolvingSymlinksInPath()) } else { reveal(url) }
    }

    func hasOtherApp(for url: URL) -> Bool {
        guard let app = defaultApp(url.resolvingSymlinksInPath()) else { return false }
        return !Self.isThisApp(app)
    }

    private static func isThisApp(_ app: URL) -> Bool {
        if app.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL { return true }
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        return Bundle(url: app)?.bundleIdentifier == identifier
    }
}
