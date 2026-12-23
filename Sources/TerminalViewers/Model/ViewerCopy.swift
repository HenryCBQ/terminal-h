import Foundation
import TerminalCore

enum ViewerCopy {
    static let loading = "Cargando…"
    static let readOnly = "Solo lectura"
    static let binaryTitle = "Este archivo no se puede mostrar"
    static let openWithDefaultApp = "Abrir con la app predeterminada"
    static let revealInFinder = "Mostrar en Finder"
    static let encodingTitle = "El texto no cabe en la codificación del archivo"
    static let saveAsUTF8 = "Guardar en UTF-8"
    static let unreadableTitle = "No se pudo abrir el archivo"
    static let spreadsheetErrorTitle = "No se pudo leer la hoja de cálculo"
    static let imageErrorDetail = "El formato de la imagen no es compatible."
    static let pdfErrorDetail = "El PDF está dañado o protegido."
    static let diskChanged = "El archivo cambió en el disco"
    static let diskDeleted = "El archivo ya no está en el disco. ⌘S lo vuelve a crear."
    static let reload = "Recargar"
    static let keepMine = "Mantener mis cambios"
    static let dismiss = "Entendido"
    static let format = "Formatear"
    static let original = "Original"
    static let applyFormat = "Aplicar formato"
    static let preview = "Vista"
    static let source = "Fuente"
    static let split = "Dividir"
    static let outline = "Índice"
    static let outlineEmpty = "Sin títulos"
    static let filterPlaceholder = "Filtrar filas"
    static let tableOptions = "Opciones de la tabla"
    static let firstRowIsHeader = "Primera fila como cabecera"
    static let saveInViewOrder = "Guardar con este orden"
    static let insertRowBelow = "Insertar fila debajo"
    static let deleteRow = "Eliminar fila"
    static let copyRow = "Copiar fila"
    static let copyCell = "Copiar celda"
    static let pasteAction = "Pegar"
    static let insertColumn = "Insertar columna"
    static let deleteColumn = "Eliminar columna"
    static let overwriteTitle = "El archivo cambió en el disco desde que lo abriste"
    static let overwriteMessage = "Si guardas, reemplazas la versión del disco con la tuya."
    static let overwrite = "Sobrescribir"
    static let cancel = "Cancelar"
    static let saveFailedTitle = "No se pudo guardar el archivo"
    static let ok = "Aceptar"
    static let applyFormatAction = "Aplicar formato JSON"
    static let toggleTaskAction = "Marcar tarea"
    static let editCellAction = "Editar celda"
    static let goToLine = "Ir a la línea"
    static let rowNumberTitle = "#"
    static let go = "Ir"
    static let copyPath = "Copiar ruta"
    static let zoomIn = "Acercar (⌘+)"
    static let zoomOut = "Alejar (⌘−)"
    static let zoomLevel = "Nivel de zoom"
    static let zoomToFit = "Ajustar a la ventana"
    static let normalSize = "Tamaño normal"
    static let pdfSearchPlaceholder = "Buscar en el PDF"

    static func zoomPercent(_ magnification: CGFloat) -> String {
        "\(Int((magnification * 100).rounded())) %"
    }

    static func pdfPage(_ page: Int, of total: Int) -> String {
        "Pág. \(CountFormat.grouped(page)) de \(CountFormat.grouped(total))"
    }

    static func pdfMatches(_ current: Int, of total: Int) -> String {
        total == 0 ? "Sin resultados" : "\(CountFormat.grouped(current)) de \(CountFormat.grouped(total))"
    }

    static func goToLineHint(lineCount: Int) -> String {
        "Escribe un número de línea entre 1 y \(CountFormat.grouped(lineCount)), o línea:columna."
    }

    static func truncatedNotice(fileSize: Int64, shown: Int = FileLoadPlan.truncatedLength) -> String {
        "Archivo de \(CountFormat.byteSize(fileSize)): se muestran solo los primeros "
            + "\(CountFormat.byteSize(Int64(shown))), en solo lectura."
    }

    static func unrepresentableText(_ encoding: TextEncoding) -> String {
        "Hay caracteres que no existen en \(encoding.displayName ?? "UTF-8"). "
            + "Puedes guardar el archivo en UTF-8 o cancelar y quitarlos."
    }

    static func lines(_ count: Int) -> String {
        CountFormat.counted(count, singular: "línea", plural: "líneas")
    }

    static func textDescription(
        language: SyntaxLanguage, lineCount: Int, encoding: TextEncoding, lineEnding: LineEnding, isTruncated: Bool
    ) -> String {
        var parts = [language.displayName, lines(lineCount)]
        if let name = encoding.displayName { parts.append(name) }
        if let name = lineEnding.displayName { parts.append(name) }
        if isTruncated { parts.append("solo lectura") }
        return parts.joined(separator: " · ")
    }

    static func jsonDescription(issue: JSONIssue?, isFormatted: Bool) -> String {
        if let issue { return "JSON con error en la línea \(CountFormat.grouped(issue.line))" }
        return isFormatted ? "JSON válido · formateado" : "JSON válido"
    }

    static func jsonError(_ issue: JSONIssue) -> String {
        "Error en la línea \(CountFormat.grouped(issue.line)), columna \(issue.column): \(issue.message)"
    }

    static func caret(line: Int, column: Int) -> String {
        "Línea \(CountFormat.grouped(line)), col. \(column)"
    }

    static func tableDescription(kindName: String, visibleRows: Int, totalRows: Int, columns: Int) -> String {
        let rows =
            visibleRows == totalRows
            ? CountFormat.counted(totalRows, singular: "fila", plural: "filas")
            : "\(CountFormat.grouped(visibleRows)) de \(CountFormat.counted(totalRows, singular: "fila", plural: "filas"))"
        return "\(kindName) · \(rows) × \(CountFormat.counted(columns, singular: "columna", plural: "columnas"))"
    }

    static func rowCount(visible: Int, total: Int) -> String {
        guard visible != total else { return CountFormat.counted(total, singular: "fila", plural: "filas") }
        return "\(CountFormat.grouped(visible)) de \(CountFormat.grouped(total))"
    }

    static func pdfDescription(pages: Int) -> String {
        "PDF · \(CountFormat.counted(pages, singular: "página", plural: "páginas"))"
    }

    static func imageDescription(width: Int, height: Int) -> String {
        "Imagen · \(width) × \(height)"
    }

    static func binaryDescription(size: Int64) -> String {
        "Archivo binario · \(CountFormat.byteSize(size))"
    }

    static func imageAlt(_ alt: String) -> String {
        "[imagen: \(alt)]"
    }

    static func columnLetter(_ index: Int) -> String {
        var number = index + 1
        var letters = ""
        while number > 0 {
            let remainder = (number - 1) % 26
            letters = String(UnicodeScalar(UInt8(65 + remainder))) + letters
            number = (number - 1) / 26
        }
        return letters
    }
}

extension ViewerCopy {
    static let missingDetail = "No existe o no tienes permiso para leerlo."
    static let reloadFailed = "No se pudo recargar el archivo"
}
