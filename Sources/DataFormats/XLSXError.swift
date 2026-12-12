import Foundation

public struct XLSXError: Error, Equatable, Sendable {
    public let message: String

    init(_ message: String) {
        self.message = message
    }

    static let unreadable = XLSXError("No se pudo leer el archivo.")
    static let notAWorkbook = XLSXError("El archivo no es un libro de Excel (.xlsx) válido.")
    static let legacyOrProtected = XLSXError(
        "El libro está protegido con contraseña o es un .xls antiguo; solo se pueden abrir archivos .xlsx.")

    static func malformedPart(_ name: String) -> XLSXError {
        XLSXError("La parte «\(name)» del libro está dañada.")
    }
}
