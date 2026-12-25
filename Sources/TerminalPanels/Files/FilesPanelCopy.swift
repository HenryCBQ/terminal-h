import SystemProbe

enum FilesPanelCopy {
    static let goUp = "Subir a la carpeta superior"
    static let goHere = "Ir en la terminal a la carpeta seleccionada"
    static let goToFolder = "Ir a esta carpeta en la terminal"
    static let noFolder = "Sin carpeta"
    static let empty = "Carpeta vacía"
    static let unreadable = "No se puede leer esta carpeta"
    static let open = "Abrir"
    static let openInNewTab = "Abrir en otra pestaña"
    static let quickLook = "Vista rápida"
    static let openDefault = "Abrir con la app predeterminada"
    static let reveal = "Mostrar en Finder"
    static let copyPath = "Copiar ruta"
    static let insertPath = "Insertar ruta en la terminal"
    static let showHidden = "Mostrar archivos ocultos"
    static let hideHidden = "Ocultar archivos ocultos"
    static let places = "Ubicaciones y discos"
    static let home = "Inicio"
    static let desktop = "Escritorio"
    static let documents = "Documentos"
    static let downloads = "Descargas"
    static let volumes = "Discos"
    static let rootDisk = "Disco del sistema ( / )"
    static let folder = "Carpeta"
    static let folderChanges = "•"
    static let measuring = "…"
    static let search = "Buscar archivos"
    static let searching = "Buscando…"
    static let noResults = "Sin resultados"
    static let newFile = "Nuevo archivo…"
    static let newFolder = "Nueva carpeta…"
    static let rename = "Renombrar…"
    static let trash = "Mover a la papelera"
    static let accept = "Aceptar"
    static let cancel = "Cancelar"
    static let noResultsPartial = "Sin resultados en los primeros elementos indexados"

    static func gitLetter(_ change: GitChange) -> String {
        switch change {
        case .untracked: "U"
        case .added: "A"
        case .renamed: "R"
        case .modified: "M"
        case .deleted: "D"
        case .conflicted: "!"
        }
    }

    static func gitDescription(_ change: GitChange, isDirectory: Bool) -> String {
        if isDirectory { return "Git: contiene cambios" }
        switch change {
        case .untracked: return "Git: nuevo, sin seguimiento"
        case .added: return "Git: añadido"
        case .renamed: return "Git: renombrado"
        case .modified: return "Git: modificado"
        case .deleted: return "Git: eliminado"
        case .conflicted: return "Git: en conflicto"
        }
    }
}
