import Foundation

public enum XLSXEditor {
    static let calcChainPart = "xl/calcChain.xml"
    static let contentTypesPart = "[Content_Types].xml"

    public static func save(_ edits: [Int: [[String]]], into original: Data) throws -> Data {
        let workbook = try XLSXWorkbook(data: original)
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: original)
        } catch let error as ZipError {
            throw XLSXError(error.message)
        }
        var replacements: [String: Data] = [:]
        for (index, rows) in edits where workbook.sheets.indices.contains(index) {
            guard rows != workbook.sheets[index].rows else { continue }
            let part = workbook.sheetParts[index]
            let xml = try text(of: part, in: archive)
            let patched = try SheetPatcher.patch(xml, original: workbook.sheets[index].rows, edited: rows, part: part)
            replacements[part] = Data(patched.utf8)
        }
        guard !replacements.isEmpty else { return original }
        let workbookXML = try text(of: XLSXWorkbook.Part.workbook, in: archive)
        replacements[XLSXWorkbook.Part.workbook] = Data(WorkbookPatcher.requestFullCalculation(workbookXML).utf8)
        if archive.entryNames.contains(calcChainPart) {
            let types = try text(of: contentTypesPart, in: archive)
            replacements[contentTypesPart] = Data(WorkbookPatcher.removingCalcChainOverride(types).utf8)
            if archive.entryNames.contains(XLSXWorkbook.Part.workbookRelationships) {
                let relationships = try text(of: XLSXWorkbook.Part.workbookRelationships, in: archive)
                replacements[XLSXWorkbook.Part.workbookRelationships] = Data(
                    WorkbookPatcher.removingCalcChainRelationship(relationships).utf8)
            }
        }
        var writer = ZipWriter()
        do {
            for name in archive.entryNames where name != calcChainPart {
                if let replacement = replacements[name] {
                    try writer.add(name, contents: replacement)
                } else {
                    try writer.add(try archive.storedEntry(name))
                }
            }
            return try writer.finish()
        } catch let error as ZipError {
            throw XLSXError(error.message)
        }
    }

    private static func text(of part: String, in archive: ZipArchive) throws -> String {
        let data: Data
        do {
            data = try archive.data(for: part)
        } catch let error as ZipError {
            throw XLSXError(error.message)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw XLSXError.unsupportedEncoding(part) }
        return text
    }
}

enum WorkbookPatcher {
    private static let workbookTailElements = [
        "oleSize", "customWorkbookViews", "pivotCaches", "smartTagPr", "smartTagTypes", "webPublishing",
        "fileRecoveryPr", "webPublishObjects", "extLst",
    ]

    static func requestFullCalculation(_ xml: String) -> String {
        let prefix = elementPrefix(of: "workbook", in: xml)
        if let range = xml.range(of: "<\(prefix)calcPr") {
            guard let end = xml[range.upperBound...].firstIndex(of: ">") else { return xml }
            let attributes = String(xml[range.upperBound..<end])
            guard !attributes.contains("fullCalcOnLoad") else {
                return xml.replacingOccurrences(
                    of: #"fullCalcOnLoad\s*=\s*("[^"]*"|'[^']*')"#, with: "fullCalcOnLoad=\"1\"",
                    options: .regularExpression, range: range.upperBound..<end)
            }
            var patched = xml
            patched.insert(contentsOf: " fullCalcOnLoad=\"1\"", at: range.upperBound)
            return patched
        }
        let element = "<\(prefix)calcPr fullCalcOnLoad=\"1\"/>"
        let anchors = workbookTailElements.map { "<\(prefix)\($0)" } + ["</\(prefix)workbook>"]
        let positions = anchors.compactMap { xml.range(of: $0)?.lowerBound }
        guard let anchor = positions.min() else { return xml }
        var patched = xml
        patched.insert(contentsOf: element, at: anchor)
        return patched
    }

    static func removingCalcChainOverride(_ xml: String) -> String {
        removingElements(in: xml, named: "Override", containing: "/xl/calcChain.xml")
    }

    static func removingCalcChainRelationship(_ xml: String) -> String {
        removingElements(in: xml, named: "Relationship", containing: "calcChain")
    }

    static func elementPrefix(of name: String, in xml: String) -> String {
        guard let range = xml.range(of: ":\(name)"), xml[..<range.lowerBound].last != "<" else { return "" }
        let start = xml[..<range.lowerBound].lastIndex(of: "<").map { xml.index(after: $0) }
        guard let start, start <= range.lowerBound else { return "" }
        let prefix = xml[start..<range.lowerBound]
        guard !prefix.isEmpty, prefix.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return "" }
        return prefix + ":"
    }

    private static func removingElements(in xml: String, named name: String, containing marker: String) -> String {
        var result = ""
        var rest = Substring(xml)
        while let start = rest.range(of: "<\(name) ") {
            guard let end = rest[start.upperBound...].range(of: "/>") else { break }
            let element = rest[start.lowerBound..<end.upperBound]
            result += rest[..<start.lowerBound]
            if !element.contains(marker) { result += element }
            rest = rest[end.upperBound...]
        }
        return result + rest
    }
}

enum SheetPatcher {
    static let maximumExactDigits = 15

    struct OriginalCell {
        let xml: Substring
        let style: String?
    }

    struct OriginalRow {
        let attributes: String
        var cells: [Int: OriginalCell] = [:]
    }

    static func patch(_ xml: String, original: [[String]], edited: [[String]], part: String) throws -> String {
        let prefix = WorkbookPatcher.elementPrefix(of: "worksheet", in: xml)
        guard let data = sheetDataRange(in: xml, prefix: prefix) else { throw XLSXError.malformedPart(part) }
        let rows = originalRows(in: xml[data.inner], prefix: prefix)
        var planned: [(row: Int, attributes: String, cells: [(column: Int, kept: OriginalCell?, value: String)])] = []
        for (rowIndex, values) in edited.enumerated() {
            let source = rows[rowIndex]
            var cells: [(column: Int, kept: OriginalCell?, value: String)] = []
            for (column, value) in values.enumerated() {
                let previous = source?.cells[column]
                let unchanged =
                    original.indices.contains(rowIndex) && original[rowIndex].indices.contains(column)
                    ? original[rowIndex][column] == value : value.isEmpty
                if let previous, unchanged {
                    cells.append((column, previous, value))
                } else if !value.isEmpty {
                    cells.append((column, nil, value))
                }
            }
            for (column, kept) in source?.cells ?? [:] where column >= values.count {
                cells.append((column, kept, ""))
            }
            cells.sort { $0.column < $1.column }
            if !cells.isEmpty || source != nil { planned.append((rowIndex, source?.attributes ?? "", cells)) }
        }
        for (rowIndex, source) in rows where rowIndex >= edited.count {
            let cells = source.cells.sorted { $0.key < $1.key }.map {
                (column: $0.key, kept: Optional($0.value), value: "")
            }
            planned.append((rowIndex, source.attributes, cells))
        }
        planned.sort { $0.row < $1.row }
        let keptMasters = Set(
            planned.flatMap(\.cells).compactMap { $0.kept.flatMap { sharedFormula(in: $0.xml, prefix: prefix) } }
                .filter(\.isMaster).map(\.group))
        var body = ""
        for row in planned {
            var cells = ""
            for cell in row.cells {
                if let kept = cell.kept {
                    if let shared = sharedFormula(in: kept.xml, prefix: prefix), !shared.isMaster,
                        !keptMasters.contains(shared.group)
                    {
                        var xml = kept.xml
                        xml.removeSubrange(shared.range)
                        cells += xml
                    } else {
                        cells += kept.xml
                    }
                } else {
                    cells += self.cell(
                        cell.value, row: row.row, column: cell.column, style: rows[row.row]?.cells[cell.column]?.style,
                        prefix: prefix)
                }
            }
            body += "<\(prefix)row r=\"\(row.row + 1)\"\(row.attributes)>\(cells)</\(prefix)row>"
        }
        var patched = xml
        patched.replaceSubrange(data.outer, with: "<\(prefix)sheetData>\(body)</\(prefix)sheetData>")
        return removingDimension(patched, prefix: prefix)
    }

    static func sharedFormula(in xml: Substring, prefix: String)
        -> (group: String, isMaster: Bool, range: Range<Substring.Index>)?
    {
        let open = "<\(prefix)f"
        var search = xml[...]
        while let start = search.range(of: open) {
            guard let following = xml[start.upperBound...].first,
                following == " " || following == ">"
                    || following == "/", let tagEnd = xml[start.upperBound...].firstIndex(of: ">")
            else {
                search = xml[start.upperBound...]
                continue
            }
            let attributeText = xml[start.upperBound..<tagEnd]
            let selfClosing = attributeText.hasSuffix("/")
            let attributes = parseAttributes(selfClosing ? attributeText.dropLast() : attributeText)
            guard attributes.contains(where: { $0.name == "t" && $0.value == "shared" }),
                let group = attributes.first(where: { $0.name == "si" })?.value
            else { return nil }
            let end: Substring.Index
            if selfClosing {
                end = xml.index(after: tagEnd)
            } else if let close = xml[tagEnd...].range(of: "</\(prefix)f>") {
                end = close.upperBound
            } else {
                return nil
            }
            return (group, attributes.contains { $0.name == "ref" }, start.lowerBound..<end)
        }
        return nil
    }

    static func cell(_ value: String, row: Int, column: Int, style: String?, prefix: String) -> String {
        let reference = columnName(column) + String(row + 1)
        let styleAttribute = style.map { " s=\"\($0)\"" } ?? ""
        if isPlainNumber(value) {
            return "<\(prefix)c r=\"\(reference)\"\(styleAttribute)><\(prefix)v>\(value)</\(prefix)v></\(prefix)c>"
        }
        return "<\(prefix)c r=\"\(reference)\"\(styleAttribute) t=\"inlineStr\"><\(prefix)is>"
            + "<\(prefix)t xml:space=\"preserve\">\(escape(value))</\(prefix)t></\(prefix)is></\(prefix)c>"
    }

    static func columnName(_ index: Int) -> String {
        var name = ""
        var value = index + 1
        while value > 0 {
            let remainder = (value - 1) % 26
            name = String(UnicodeScalar(UInt8(65 + remainder))) + name
            value = (value - 1) / 26
        }
        return name
    }

    static func isPlainNumber(_ text: String) -> Bool {
        let significantDigits = text.utf8.filter { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }.count
        guard !text.isEmpty, significantDigits <= maximumExactDigits, Double(text)?.isFinite == true else {
            return false
        }
        var sawDigit = false
        var sawDot = false
        for (offset, character) in text.enumerated() {
            switch character {
            case "-" where offset == 0: continue
            case "0"..."9": sawDigit = true
            case "." where !sawDot: sawDot = true
            default: return false
            }
        }
        let digits = text.drop { $0 == "-" }
        if digits.count > 1, digits.first == "0", digits.dropFirst().first != "." { return false }
        return sawDigit && text.last != "."
    }

    static func escape(_ text: String) -> String {
        var result = ""
        for scalar in OOXMLText.protectingEscapes(text).unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result.unicodeScalars.append(scalar)
            default:
                if scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF {
                    result += String(format: "_x%04X_", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    private static func sheetDataRange(in xml: String, prefix: String)
        -> (outer: Range<String.Index>, inner: Range<String.Index>)?
    {
        guard let open = xml.range(of: "<\(prefix)sheetData"),
            let openEnd = xml[open.upperBound...].firstIndex(of: ">")
        else { return nil }
        if xml[xml.index(before: openEnd)] == "/" {
            let after = xml.index(after: openEnd)
            return (open.lowerBound..<after, after..<after)
        }
        let contentStart = xml.index(after: openEnd)
        guard let close = xml[contentStart...].range(of: "</\(prefix)sheetData>") else { return nil }
        return (open.lowerBound..<close.upperBound, contentStart..<close.lowerBound)
    }

    static func originalRows(in data: Substring, prefix: String) -> [Int: OriginalRow] {
        var rows: [Int: OriginalRow] = [:]
        var rest = data
        var nextRow = 0
        let rowOpen = "<\(prefix)row"
        while let open = rest.range(of: rowOpen) {
            guard let tagEnd = rest[open.upperBound...].firstIndex(of: ">") else { break }
            let attributeText = rest[open.upperBound..<tagEnd]
            let selfClosing = attributeText.hasSuffix("/")
            let attributes = parseAttributes(selfClosing ? attributeText.dropLast() : attributeText)
            let declared = attributes.first { $0.name == "r" }.flatMap { SheetReader.rowIndex($0.value) }
            let index = min(max(declared ?? nextRow, nextRow), SheetReader.Limits.maximumRow - 1)
            nextRow = index + 1
            let kept = attributes.filter { $0.name != "r" && $0.name != "spans" }
                .map { " \($0.name)=\"\($0.value)\"" }.joined()
            var row = OriginalRow(attributes: kept)
            let bodyStart = rest.index(after: tagEnd)
            if selfClosing {
                rows[index] = row
                rest = rest[bodyStart...]
                continue
            }
            let close = rest[bodyStart...].range(of: "</\(prefix)row>")
            let body = rest[bodyStart..<(close?.lowerBound ?? rest.endIndex)]
            row.cells = originalCells(in: body, prefix: prefix)
            rows[index] = row
            rest = close.map { rest[$0.upperBound...] } ?? rest[rest.endIndex...]
        }
        return rows
    }

    private static func originalCells(in body: Substring, prefix: String) -> [Int: OriginalCell] {
        var cells: [Int: OriginalCell] = [:]
        var rest = body
        var nextColumn = 0
        let cellOpen = "<\(prefix)c"
        while let open = rest.range(of: cellOpen) {
            guard let following = rest[open.upperBound...].first,
                following == " " || following == ">"
                    || following == "/"
            else {
                rest = rest[open.upperBound...]
                continue
            }
            guard let tagEnd = rest[open.upperBound...].firstIndex(of: ">") else { break }
            let attributeText = rest[open.upperBound..<tagEnd]
            let selfClosing = attributeText.hasSuffix("/")
            let attributes = parseAttributes(selfClosing ? attributeText.dropLast() : attributeText)
            let reference = attributes.first { $0.name == "r" }.flatMap { CellReference.columnIndex($0.value) }
            let column = reference ?? nextColumn
            nextColumn = column + 1
            let end: String.Index
            if selfClosing {
                end = rest.index(after: tagEnd)
            } else if let close = rest[tagEnd...].range(of: "</\(prefix)c>") {
                end = close.upperBound
            } else {
                break
            }
            var xml = rest[open.lowerBound..<end]
            if reference == nil {
                let named = "<\(prefix)c r=\"\(columnName(column))\"" + xml.dropFirst(cellOpen.count)
                xml = Substring(named)
            }
            cells[column] = OriginalCell(xml: xml, style: attributes.first { $0.name == "s" }?.value)
            rest = rest[end...]
        }
        return cells
    }

    private static func parseAttributes(_ text: Substring) -> [(name: String, value: String)] {
        var result: [(String, String)] = []
        var rest = text
        while let equals = rest.firstIndex(of: "=") {
            let name = rest[..<equals].trimmingCharacters(in: .whitespacesAndNewlines)
            let afterEquals = rest[rest.index(after: equals)...].drop { $0 == " " }
            guard let quote = afterEquals.first, quote == "\"" || quote == "'" else { break }
            let valueStart = afterEquals.index(after: afterEquals.startIndex)
            guard let valueEnd = afterEquals[valueStart...].firstIndex(of: quote) else { break }
            result.append((name, String(afterEquals[valueStart..<valueEnd])))
            rest = afterEquals[afterEquals.index(after: valueEnd)...]
        }
        return result
    }

    private static func removingDimension(_ xml: String, prefix: String) -> String {
        guard let open = xml.range(of: "<\(prefix)dimension"),
            let end = xml[open.upperBound...].range(of: "/>")
        else { return xml }
        var patched = xml
        patched.removeSubrange(open.lowerBound..<end.upperBound)
        return patched
    }
}
