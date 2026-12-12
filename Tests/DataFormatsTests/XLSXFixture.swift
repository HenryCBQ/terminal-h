import Foundation

enum XLSXFixture {
    static let mainNamespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    static let relationshipNamespace = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let packageNamespace = "http://schemas.openxmlformats.org/package/2006/relationships"

    static func workbook(sheets: [String], date1904: Bool = false) -> String {
        let entries = sheets.enumerated().map { index, name in
            "<sheet name=\"\(name)\" sheetId=\"\(index + 1)\" r:id=\"rId\(index + 1)\"/>"
        }
        let properties = date1904 ? "<workbookPr date1904=\"1\"/>" : "<workbookPr/>"
        return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <workbook xmlns="\(mainNamespace)" xmlns:r="\(relationshipNamespace)">\(properties)\
            <sheets>\(entries.joined())</sheets></workbook>
            """
    }

    static func relationships(targets: [String], sharedStrings: Bool = true) -> String {
        var entries = targets.enumerated().map { index, target in
            "<Relationship Id=\"rId\(index + 1)\" Type=\"\(relationshipNamespace)/worksheet\" Target=\"\(target)\"/>"
        }
        entries.append("<Relationship Id=\"rIdS\" Type=\"\(relationshipNamespace)/styles\" Target=\"styles.xml\"/>")
        if sharedStrings {
            let type = "\(relationshipNamespace)/sharedStrings"
            entries.append("<Relationship Id=\"rIdT\" Type=\"\(type)\" Target=\"sharedStrings.xml\"/>")
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <Relationships xmlns="\(packageNamespace)">\(entries.joined())</Relationships>
            """
    }

    static func sharedStrings(_ items: [String]) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="\(mainNamespace)" count="\(items.count)" uniqueCount="\(items.count)">\(items.joined())</sst>
        """
    }

    static let styles = """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet xmlns="\(mainNamespace)">\
        <numFmts count="2"><numFmt numFmtId="164" formatCode="dd/mm/yyyy\\ hh:mm"/>\
        <numFmt numFmtId="165" formatCode="#,##0.00 &quot;días&quot;"/></numFmts>\
        <cellStyleXfs count="1"><xf numFmtId="14"/></cellStyleXfs>\
        <cellXfs count="4"><xf numFmtId="0"/><xf numFmtId="14"/><xf numFmtId="164"/><xf numFmtId="165"/></cellXfs>\
        </styleSheet>
        """

    static func sheet(_ rows: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="\(mainNamespace)"><sheetData>\(rows)</sheetData></worksheet>
        """
    }

    static func archive(
        sheets: [(name: String, xml: String)], sharedStrings: String?, date1904: Bool = false,
        absoluteTargets: Bool = false
    ) -> Data {
        var zip = ZipFixture()
        zip.add("[Content_Types].xml", "<Types/>")
        zip.add("xl/workbook.xml", workbook(sheets: sheets.map(\.name), date1904: date1904))
        let targets = sheets.indices.map { index in
            absoluteTargets ? "/xl/worksheets/sheet\(index + 1).xml" : "worksheets/sheet\(index + 1).xml"
        }
        zip.add("xl/_rels/workbook.xml.rels", relationships(targets: targets, sharedStrings: sharedStrings != nil))
        zip.add("xl/styles.xml", styles)
        if let sharedStrings {
            zip.add("xl/sharedStrings.xml", sharedStrings, deflated: true)
        }
        for (index, sheet) in sheets.enumerated() {
            zip.add("xl/worksheets/sheet\(index + 1).xml", sheet.xml, deflated: true)
        }
        return zip.data()
    }
}
