public enum SidebarSection: String, CaseIterable, Sendable {
    case files, system, processes, apps

    var title: String {
        switch self {
        case .files: "Archivos"
        case .system: "Sistema"
        case .processes: "Procesos"
        case .apps: "Apps"
        }
    }

    var symbolName: String {
        switch self {
        case .files: "folder"
        case .system: "waveform.path.ecg"
        case .processes: "list.bullet.rectangle"
        case .apps: "square.grid.2x2"
        }
    }
}
