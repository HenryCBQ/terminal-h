import AppKit
import TerminalCore

public final class TerminalEngine {
    private let resourcesDirectory: URL?
    private var palette: ThemePalette
    private var config: AppConfig
    private let surfaces = NSHashTable<VTSurfaceView>.weakObjects()

    public init(config: AppConfig, resourcesDirectory: URL?, palette: ThemePalette) {
        self.config = config
        self.resourcesDirectory = resourcesDirectory
        self.palette = palette
    }

    public func makeSurface(workingDirectory: String?) -> TerminalSurface {
        let surface = VTSurfaceView(
            options: VTSurfaceOptions(
                config: config, palette: palette, resourcesDirectory: resourcesDirectory,
                workingDirectory: workingDirectory))
        surfaces.add(surface)
        return surface
    }

    public static func sweepStalePromptFiles() {
        DispatchQueue.global(qos: .utility).async { TerminalSession.sweepStalePromptFiles() }
    }

    public func apply(palette: ThemePalette) {
        self.palette = palette
        surfaces.allObjects.forEach { $0.apply(palette: palette) }
    }

    public func apply(_ config: AppConfig) {
        self.config = config
        surfaces.allObjects.forEach { $0.apply(config) }
    }
}
