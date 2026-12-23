public struct KeyShortcut: Hashable, Sendable {
    public enum Modifier: Hashable, Sendable {
        case command
        case shift
        case option
        case control
    }

    public let key: String
    public let modifiers: Set<Modifier>

    public init(_ key: String, _ modifiers: Set<Modifier> = [.command]) {
        self.key = key
        self.modifiers = modifiers
    }

    public static let upArrow = "\u{F700}"
    public static let downArrow = "\u{F701}"

    public var symbol: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case Self.upArrow: return text + "↑"
        case Self.downArrow: return text + "↓"
        default: return text + key.uppercased()
        }
    }
}

public enum AppCommand: String, CaseIterable, Sendable {
    case newTab
    case newWindow
    case duplicateTab
    case closeTab
    case nextTab
    case previousTab
    case splitRight
    case splitDown
    case closePane
    case nextPane
    case previousPane
    case openFile
    case searchFiles
    case saveFile
    case find
    case findNext
    case findPrevious
    case showHistory
    case clearScreen
    case previousBlock
    case nextBlock
    case copyBlockOutput
    case copyBlockCommand
    case increaseFontSize
    case decreaseFontSize
    case resetFontSize
    case showPalette
    case toggleSidebar
    case showFiles
    case showSystem
    case showProcesses
    case showApps
    case openConfig
    case openSnippets
    case reloadConfig

    public var title: String {
        switch self {
        case .newTab: return "Nueva pestaña"
        case .newWindow: return "Nueva ventana"
        case .duplicateTab: return "Duplicar pestaña"
        case .closeTab: return "Cerrar pestaña"
        case .nextTab: return "Pestaña siguiente"
        case .previousTab: return "Pestaña anterior"
        case .splitRight: return "Dividir a la derecha"
        case .splitDown: return "Dividir hacia abajo"
        case .closePane: return "Cerrar panel"
        case .nextPane: return "Panel siguiente"
        case .previousPane: return "Panel anterior"
        case .openFile: return "Abrir archivo…"
        case .searchFiles: return "Buscar archivos en la carpeta…"
        case .saveFile: return "Guardar"
        case .find: return "Buscar…"
        case .findNext: return "Buscar siguiente"
        case .findPrevious: return "Buscar anterior"
        case .showHistory: return "Historial de comandos"
        case .clearScreen: return "Limpiar pantalla"
        case .previousBlock: return "Bloque anterior"
        case .nextBlock: return "Bloque siguiente"
        case .copyBlockOutput: return "Copiar salida del bloque"
        case .copyBlockCommand: return "Copiar comando del bloque"
        case .increaseFontSize: return "Aumentar letra"
        case .decreaseFontSize: return "Reducir letra"
        case .resetFontSize: return "Tamaño de letra normal"
        case .showPalette: return "Paleta de comandos…"
        case .toggleSidebar: return "Mostrar u ocultar la barra lateral"
        case .showFiles: return "Barra lateral: archivos"
        case .showSystem: return "Barra lateral: salud del sistema"
        case .showProcesses: return "Barra lateral: procesos"
        case .showApps: return "Barra lateral: apps instaladas"
        case .openConfig: return "Configuración…"
        case .openSnippets: return "Editar snippets…"
        case .reloadConfig: return "Recargar configuración y snippets"
        }
    }

    public var shortcut: KeyShortcut? {
        switch self {
        case .newTab: return KeyShortcut("t")
        case .newWindow: return KeyShortcut("n")
        case .duplicateTab: return KeyShortcut("t", [.command, .option])
        case .closeTab: return KeyShortcut("w", [.command, .shift])
        case .nextTab: return KeyShortcut("]", [.command, .shift])
        case .previousTab: return KeyShortcut("[", [.command, .shift])
        case .splitRight: return KeyShortcut("d")
        case .splitDown: return KeyShortcut("d", [.command, .shift])
        case .closePane: return KeyShortcut("w")
        case .nextPane: return KeyShortcut("]")
        case .previousPane: return KeyShortcut("[")
        case .openFile: return KeyShortcut("o")
        case .searchFiles: return KeyShortcut("o", [.command, .shift])
        case .saveFile: return KeyShortcut("s")
        case .find: return KeyShortcut("f")
        case .findNext: return KeyShortcut("g")
        case .findPrevious: return KeyShortcut("g", [.command, .shift])
        case .showHistory: return KeyShortcut("h", [.command, .shift])
        case .clearScreen: return KeyShortcut("k")
        case .previousBlock: return KeyShortcut(KeyShortcut.upArrow)
        case .nextBlock: return KeyShortcut(KeyShortcut.downArrow)
        case .copyBlockOutput: return KeyShortcut("c", [.command, .option])
        case .copyBlockCommand: return KeyShortcut("c", [.command, .shift])
        case .increaseFontSize: return KeyShortcut("+")
        case .decreaseFontSize: return KeyShortcut("-")
        case .resetFontSize: return KeyShortcut("0")
        case .showPalette: return KeyShortcut("p")
        case .toggleSidebar: return KeyShortcut("b")
        case .showFiles: return KeyShortcut("1", [.command, .control])
        case .showSystem: return KeyShortcut("2", [.command, .control])
        case .showProcesses: return KeyShortcut("3", [.command, .control])
        case .showApps: return KeyShortcut("4", [.command, .control])
        case .openConfig: return KeyShortcut(",")
        case .openSnippets: return nil
        case .reloadConfig: return KeyShortcut("r", [.command, .shift])
        }
    }

    public var showsInPalette: Bool { self != .showPalette }
}
