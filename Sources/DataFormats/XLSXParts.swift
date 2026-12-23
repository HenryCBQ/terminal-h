import Foundation

struct XLSXSheetReference {
    let name: String
    let relationshipID: String?
}

final class WorkbookReader: XMLElementReader {
    private(set) var sheets: [XLSXSheetReference] = []
    private(set) var usesDate1904 = false

    override func start(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "sheet":
            let sheetName = Self.attribute(attributes, "name") ?? ""
            let relationshipID = attributes["r:id"] ?? attributes.first { $0.key.hasSuffix(":id") }?.value
            sheets.append(XLSXSheetReference(name: sheetName, relationshipID: relationshipID))
        case "workbookPr":
            let value = (Self.attribute(attributes, "date1904") ?? "").lowercased()
            usesDate1904 = value == "1" || value == "true"
        default:
            break
        }
    }
}

struct XLSXRelationship {
    let id: String
    let type: String
    let target: String
}

final class RelationshipsReader: XMLElementReader {
    private(set) var relationships: [XLSXRelationship] = []

    override func start(_ name: String, _ attributes: [String: String]) {
        guard name == "Relationship", let id = attributes["Id"], let target = attributes["Target"] else { return }
        guard (attributes["TargetMode"] ?? "") != "External" else { return }
        relationships.append(XLSXRelationship(id: id, type: attributes["Type"] ?? "", target: target))
    }

    static func resolve(_ target: String, relativeTo directory: String) -> String {
        let isAbsolute = target.hasPrefix("/")
        var components = isAbsolute ? [] : directory.split(separator: "/").map(String.init)
        for component in target.split(separator: "/") {
            switch component {
            case ".":
                continue
            case "..":
                if !components.isEmpty { components.removeLast() }
            default:
                components.append(String(component))
            }
        }
        return components.joined(separator: "/")
    }
}

final class SharedStringsReader: XMLElementReader {
    private(set) var strings: [String] = []
    private var current = ""
    private var insideItem = false
    private var insideText = false
    private var phoneticDepth = 0

    override func start(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "si":
            insideItem = true
            current = ""
        case "rPh":
            phoneticDepth += 1
        case "t":
            insideText = insideItem && phoneticDepth == 0
        default:
            break
        }
    }

    override func end(_ name: String) {
        switch name {
        case "si":
            strings.append(OOXMLText.unescape(current))
            insideItem = false
        case "rPh":
            phoneticDepth = max(0, phoneticDepth - 1)
        case "t":
            insideText = false
        default:
            break
        }
    }

    override func text(_ string: String) {
        if insideText { current += string }
    }
}

final class StylesReader: XMLElementReader {
    private(set) var customFormats: [Int: String] = [:]
    private(set) var cellFormatIDs: [Int] = []
    private var insideCellFormats = false

    override func start(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "numFmt":
            if let id = Self.attribute(attributes, "numFmtId").flatMap(Int.init),
                let code = Self.attribute(attributes, "formatCode")
            {
                customFormats[id] = code
            }
        case "cellXfs":
            insideCellFormats = true
        case "xf" where insideCellFormats:
            cellFormatIDs.append(Self.attribute(attributes, "numFmtId").flatMap(Int.init) ?? 0)
        default:
            break
        }
    }

    override func end(_ name: String) {
        if name == "cellXfs" { insideCellFormats = false }
    }

    func dateStyles() -> [Int: XLSXDateKind] {
        var styles: [Int: XLSXDateKind] = [:]
        for (index, formatID) in cellFormatIDs.enumerated() {
            styles[index] = XLSXDateFormat.kind(formatID: formatID, customCode: customFormats[formatID])
        }
        return styles
    }
}

enum OOXMLText {
    static func protectingEscapes(_ text: String) -> String {
        guard text.contains("_x") else { return text }
        return text.replacingOccurrences(
            of: "_(?=x[0-9A-Fa-f]{4}_)", with: "_x005F_", options: .regularExpression)
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("_x") else { return text }
        var result = ""
        var remainder = Substring(text)
        while let range = remainder.range(of: "_x") {
            result += remainder[..<range.lowerBound]
            let afterMarker = remainder[range.upperBound...]
            let hex = afterMarker.prefix(4)
            let closing = afterMarker.dropFirst(4).first
            if hex.count == 4, closing == "_", let value = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(value) {
                result.unicodeScalars.append(scalar)
                remainder = afterMarker.dropFirst(5)
            } else {
                result += "_x"
                remainder = afterMarker
            }
        }
        result += remainder
        return result
    }
}
