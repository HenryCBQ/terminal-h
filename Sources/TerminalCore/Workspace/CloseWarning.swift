public enum CloseScope: Sendable {
    case pane
    case tab
    case tabs(Int)
    case window
    case application
}

public struct CloseWarning: Equatable, Sendable {
    public let title: String
    public let detail: String
    public let confirmTitle: String

    public static let cancelTitle = "Cancelar"

    public init?(scope: CloseScope, runningProcesses: [String]) {
        var seen = Set<String>()
        let names = runningProcesses.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard let first = names.first else { return nil }
        switch scope {
        case .pane:
            title = "¿Cerrar este panel?"
            confirmTitle = "Cerrar"
        case .tab:
            title = "¿Cerrar esta pestaña?"
            confirmTitle = "Cerrar"
        case .tabs(let count):
            title = count == 1 ? "¿Cerrar esta pestaña?" : "¿Cerrar \(count) pestañas?"
            confirmTitle = "Cerrar"
        case .window:
            title = "¿Cerrar esta ventana?"
            confirmTitle = "Cerrar"
        case .application:
            title = "¿Salir de terminal-h?"
            confirmTitle = "Salir"
        }
        if names.count == 1 {
            detail = "Se terminará «\(first)», que sigue en ejecución."
        } else {
            let quoted = names.map { "«\($0)»" }
            let list = quoted.dropLast().joined(separator: ", ") + " y " + (quoted.last ?? "")
            detail = "Se terminarán \(list), que siguen en ejecución."
        }
    }

    public init?(unsavedDocuments documents: [String]) {
        var seen = Set<String>()
        let names = documents.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard let first = names.first else { return nil }
        title = "¿Descartar los cambios sin guardar?"
        confirmTitle = "Descartar"
        if names.count == 1 {
            detail = "«\(first)» tiene cambios que no se han guardado."
        } else {
            let quoted = names.map { "«\($0)»" }
            let list = quoted.dropLast().joined(separator: ", ") + " y " + (quoted.last ?? "")
            detail = "\(list) tienen cambios que no se han guardado."
        }
    }
}
