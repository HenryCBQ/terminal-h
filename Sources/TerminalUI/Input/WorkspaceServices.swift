import AppKit
import TerminalCore
import TerminalViewers

public final class WorkspaceServices {
    public var config: AppConfig
    public let history = CommandHistory()
    var externalFiles = ExternalFiles.system

    public init(config: AppConfig) {
        self.config = config
    }

    var editorFont: NSFont {
        let size = CGFloat(config.fontSize) + 1
        if let family = config.fontFamily, !family.isEmpty, let font = NSFont(name: family, size: size) { return font }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }
}
