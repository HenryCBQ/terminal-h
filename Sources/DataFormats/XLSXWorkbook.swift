import Foundation

public struct XLSXSheet: Equatable, Sendable {
    public let name: String
    public let rows: [[String]]

    public var columnCount: Int {
        rows.reduce(0) { max($0, $1.count) }
    }
}

public struct XLSXWorkbook: Sendable {
    enum Part {
        static let workbook = "xl/workbook.xml"
        static let workbookRelationships = "xl/_rels/workbook.xml.rels"
        static let workbookDirectory = "xl"
        static let sharedStrings = "xl/sharedStrings.xml"
        static let styles = "xl/styles.xml"
        static let sharedStringsType = "/sharedStrings"
        static let stylesType = "/styles"
    }

    static let compoundFileSignature: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0]

    public let sheets: [XLSXSheet]
    let sheetParts: [String]

    public init(url: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw XLSXError.unreadable
        }
        try self.init(data: data)
    }

    public init(data: Data) throws {
        let archive = try Self.openArchive(data)
        let package = Package(archive: archive)
        guard let workbookData = try package.part(Part.workbook) else { throw XLSXError.notAWorkbook }
        let workbook = WorkbookReader()
        try workbook.read(workbookData, part: Part.workbook)
        let relationships = try package.relationships()
        let context = SheetReader.Context(
            sharedStrings: try package.sharedStrings(relationships),
            dateStyles: try package.dateStyles(relationships),
            usesDate1904: workbook.usesDate1904)
        var sheets: [XLSXSheet] = []
        var parts: [String] = []
        var seen = Set<String>()
        for (index, reference) in workbook.sheets.enumerated() {
            let path = package.sheetPath(reference, index: index, relationships: relationships)
            let rows = seen.insert(path).inserted ? try package.sheetRows(path, context: context) : []
            sheets.append(XLSXSheet(name: reference.name, rows: rows))
            parts.append(path)
        }
        self.sheets = sheets
        self.sheetParts = parts
    }

    private static func openArchive(_ data: Data) throws -> ZipArchive {
        if data.prefix(compoundFileSignature.count).elementsEqual(compoundFileSignature) {
            throw XLSXError.legacyOrProtected
        }
        do {
            return try ZipArchive(data: data)
        } catch let error as ZipError {
            throw XLSXError(error.message)
        }
    }

    private struct Package {
        let archive: ZipArchive
        let names: Set<String>

        init(archive: ZipArchive) {
            self.archive = archive
            self.names = Set(archive.entryNames)
        }

        func part(_ name: String) throws -> Data? {
            guard names.contains(name) else { return nil }
            do {
                return try archive.data(for: name)
            } catch let error as ZipError {
                throw XLSXError(error.message)
            }
        }

        func relationships() throws -> [XLSXRelationship] {
            guard let data = try part(Part.workbookRelationships) else { return [] }
            let reader = RelationshipsReader()
            try reader.read(data, part: Part.workbookRelationships)
            return reader.relationships
        }

        func path(ofType suffix: String, in relationships: [XLSXRelationship], fallback: String) -> String {
            guard let relationship = relationships.first(where: { $0.type.hasSuffix(suffix) }) else { return fallback }
            return RelationshipsReader.resolve(relationship.target, relativeTo: Part.workbookDirectory)
        }

        func sharedStrings(_ relationships: [XLSXRelationship]) throws -> [String] {
            let name = path(ofType: Part.sharedStringsType, in: relationships, fallback: Part.sharedStrings)
            guard let data = try part(name) else { return [] }
            let reader = SharedStringsReader()
            try reader.read(data, part: name)
            return reader.strings
        }

        func dateStyles(_ relationships: [XLSXRelationship]) throws -> [Int: XLSXDateKind] {
            let name = path(ofType: Part.stylesType, in: relationships, fallback: Part.styles)
            guard let data = try part(name) else { return [:] }
            let reader = StylesReader()
            try reader.read(data, part: name)
            return reader.dateStyles()
        }

        func sheetPath(_ reference: XLSXSheetReference, index: Int, relationships: [XLSXRelationship]) -> String {
            if let id = reference.relationshipID, let relationship = relationships.first(where: { $0.id == id }) {
                return RelationshipsReader.resolve(relationship.target, relativeTo: Part.workbookDirectory)
            }
            return "xl/worksheets/sheet\(index + 1).xml"
        }

        func sheetRows(_ name: String, context: SheetReader.Context) throws -> [[String]] {
            guard let data = try part(name) else { return [] }
            let reader = SheetReader(context: context)
            try reader.read(data, part: name)
            return reader.finishedRows()
        }
    }
}
