import Testing

@testable import TerminalCore

struct JSONFormatterTests {
    @Test func prettyPreservesKeyOrderAndNumberSpelling() {
        let source = "{\"z\":1.50,\"a\":[1e10,-0,\"\\u00e9\"],\"m\":{\"x\":null,\"y\":true}}"
        let expected = """
            {
              "z": 1.50,
              "a": [
                1e10,
                -0,
                "\\u00e9"
              ],
              "m": {
                "x": null,
                "y": true
              }
            }
            """
        #expect(JSONFormatter.pretty(source) == .success(expected))
    }

    @Test func prettyHonoursIndentAndEmptyContainers() {
        #expect(
            JSONFormatter.pretty("{\"a\":{},\"b\":[ ]}", indent: 4) == .success("{\n    \"a\": {},\n    \"b\": []\n}"))
        #expect(JSONFormatter.pretty("[]") == .success("[]"))
        #expect(JSONFormatter.pretty(" \"solo\" ") == .success("\"solo\""))
    }

    @Test func minifiedRemovesWhitespaceOutsideStrings() {
        #expect(
            JSONFormatter.minified("{ \"a b\" : [ 1 , 2 ] ,\n \"c\" : \"x y\" }")
                == .success("{\"a b\":[1,2],\"c\":\"x y\"}"))
    }

    @Test func acceptsByteOrderMark() {
        #expect(JSONFormatter.minified("\u{FEFF}{\"a\": 1}") == .success("{\"a\":1}"))
        #expect(JSONFormatter.validate("\u{FEFF}[1,") == JSONIssue(line: 1, column: 4, message: "Se esperaba un valor"))
    }

    @Test func validDocumentsHaveNoIssue() {
        #expect(JSONFormatter.validate("{\"a\": [1, 2.5, -3e-2, \"\\n\", false]}") == nil)
    }

    @Test func missingColonIsReportedAtItsPosition() {
        let issue = JSONFormatter.validate("{\n  \"a\" 1\n}")
        #expect(issue == JSONIssue(line: 2, column: 7, message: "Se esperaba «:» después de la clave"))
    }

    @Test func missingCommaOrClose() {
        #expect(JSONFormatter.validate("[1 2]") == JSONIssue(line: 1, column: 4, message: "Falta una coma o un cierre"))
        #expect(
            JSONFormatter.validate("{\"a\": 1") == JSONIssue(line: 1, column: 8, message: "Falta una coma o un cierre"))
    }

    @Test func trailingTextAfterTheEnd() {
        #expect(
            JSONFormatter.validate("{} x")
                == JSONIssue(line: 1, column: 4, message: "Texto inesperado después del final"))
    }

    @Test func unterminatedStringPointsAtItsStart() {
        #expect(
            JSONFormatter.validate("{\"clave\": \"abc") == JSONIssue(line: 1, column: 11, message: "Cadena sin cerrar"))
    }

    @Test func columnsCountCharactersNotBytes() {
        #expect(JSONFormatter.validate("[\"ñañá\" 1]")?.column == 9)
    }

    @Test func otherErrors() {
        #expect(JSONFormatter.validate("")?.message == "El documento está vacío")
        #expect(JSONFormatter.validate("[1,]")?.message == "Sobra una coma antes del cierre")
        #expect(JSONFormatter.validate("{\"a\":1,}")?.message == "Sobra una coma antes del cierre")
        #expect(JSONFormatter.validate("{a: 1}")?.message == "Se esperaba una clave entre comillas")
        #expect(JSONFormatter.validate("[01]")?.message == "Número no válido")
        #expect(JSONFormatter.validate("[1.]")?.message == "Número no válido")
        #expect(JSONFormatter.validate("[tru]")?.message == "Valor no reconocido")
        #expect(JSONFormatter.validate("[\"\\x\"]")?.message == "Secuencia de escape no válida")
    }

    @Test func deepNestingDoesNotExhaustTheStack() {
        let depth = 100_000
        let deep = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        #expect(JSONFormatter.validate(deep) == nil)
        #expect(JSONFormatter.minified(deep) == .success(deep))
        #expect(JSONFormatter.validate(String(repeating: "[", count: depth))?.message == "Se esperaba un valor")
    }

    @Test func failuresPropagateThroughPrettyAndMinified() {
        let expected = JSONIssue(line: 1, column: 4, message: "Falta una coma o un cierre")
        #expect(JSONFormatter.pretty("[1 2]") == .failure(expected))
        #expect(JSONFormatter.minified("[1 2]") == .failure(expected))
    }

    @Test func deepNestingDoesNotMultiplyTheIndentation() throws {
        let deep = String(repeating: "[", count: 400) + String(repeating: "]", count: 400)
        let output = try JSONFormatter.pretty(deep, indent: 4).get()
        #expect(output.split(separator: "\n").allSatisfy { $0.count <= 64 * 4 + 2 })
    }
}
