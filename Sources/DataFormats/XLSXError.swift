import Foundation

public struct XLSXError: LocalizedError, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }

    static let unreadable = XLSXError("No se pudo leer el archivo.")
    static let notAWorkbook = XLSXError("El archivo no es un libro de Excel (.xlsx) válido.")
    static let legacyOrProtected = XLSXError(
        "El libro está protegido con contraseña o es un .xls antiguo; solo se pueden abrir archivos .xlsx.")

    static let tooLarge = XLSXError("La hoja tiene demasiadas celdas para abrirla (más de 4 millones).")

    static func unsupportedEncoding(_ name: String) -> XLSXError {
        XLSXError("La parte «\(name)» no está en UTF-8; este libro no se puede guardar.")
    }

    static func malformedPart(_ name: String) -> XLSXError {
        XLSXError("La parte «\(name)» del libro está dañada.")
    }
}
