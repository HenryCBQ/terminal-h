import Foundation
import TerminalCore
import Testing

@testable import TerminalViewers

struct ViewerKindTests {
    private let text = Data("hola\nmundo\n".utf8)

    @Test func picksViewersByExtension() {
        #expect(ViewerKind.detect(fileName: "foto.PNG", sample: Data()) == .external)
        #expect(ViewerKind.detect(fileName: "logo.svg", sample: text) == .text(.xml))
        #expect(ViewerKind.detect(fileName: "manual.pdf", sample: Data([0x25, 0x50])) == .external)
        #expect(ViewerKind.detect(fileName: "datos.xlsx", sample: Data([0x50, 0x4B, 0, 0])) == .spreadsheet)
        #expect(ViewerKind.detect(fileName: "datos.csv", sample: text) == .table(delimiter: nil))
        #expect(ViewerKind.detect(fileName: "datos.tsv", sample: text) == .table(delimiter: "\t"))
        #expect(ViewerKind.detect(fileName: "datos.tab", sample: text) == .table(delimiter: "\t"))
    }

    @Test func textFormatsFollowTheSyntaxLanguage() {
        #expect(ViewerKind.detect(fileName: "package.json", sample: text) == .json)
        #expect(ViewerKind.detect(fileName: "README.md", sample: text) == .markdown)
        #expect(ViewerKind.detect(fileName: "main.swift", sample: text) == .text(.swift))
        #expect(ViewerKind.detect(fileName: "config.yaml", sample: text) == .text(.yaml))
        #expect(ViewerKind.detect(fileName: "Info.plist", sample: text) == .text(.xml))
        #expect(ViewerKind.detect(fileName: ".env", sample: text) == .text(.dotenv))
        #expect(ViewerKind.detect(fileName: "Makefile", sample: text) == .text(.makefile))
        #expect(ViewerKind.detect(fileName: "notas", sample: text) == .text(.plain))
    }

    @Test func shebangChoosesTheLanguageOfExtensionlessScripts() {
        let script = Data("#!/usr/bin/env bash\necho hola\n".utf8)
        #expect(ViewerKind.detect(fileName: "deploy", sample: script) == .text(.shell))
    }

    @Test func nulBytesMeanBinaryEvenWithATextExtension() {
        let binary = Data([0x48, 0x00, 0x49])
        #expect(ViewerKind.detect(fileName: "raro.txt", sample: binary) == .binary)
        #expect(ViewerKind.detect(fileName: "programa", sample: binary) == .binary)
        #expect(ViewerKind.detect(fileName: "datos.csv", sample: binary) == .binary)
    }

    @Test func sniffingOnlyLooksAtTheFirstEightKilobytes() {
        var data = Data(repeating: 0x41, count: BinarySniffer.sniffLength)
        data.append(0)
        #expect(!BinarySniffer.isBinary(data))
        data[10] = 0
        #expect(BinarySniffer.isBinary(data))
    }

    @Test func utf16WithByteOrderMarkIsText() {
        var data = Data([0xFF, 0xFE])
        data.append("hola".data(using: .utf16LittleEndian) ?? Data())
        #expect(!BinarySniffer.isBinary(data))
        #expect(ViewerKind.detect(fileName: "notas.txt", sample: data) == .text(.plain))
    }

    @Test func onlyTextualKindsAreTruncated() {
        let large = FileLoadPlan.largeFileThreshold + 1
        #expect(FileLoadPlan.plan(fileSize: large, kind: .text(.plain)).isTruncated)
        #expect(FileLoadPlan.plan(fileSize: large, kind: .table(delimiter: nil)).isTruncated)
        #expect(!FileLoadPlan.plan(fileSize: large, kind: .external).isTruncated)
        #expect(!FileLoadPlan.plan(fileSize: large, kind: .spreadsheet).isTruncated)
    }

    @Test func tableHeadersFallBackToColumnLetters() {
        var model = TableModel(rows: [["nombre", ""], ["Ana", "34"]], hasHeader: true)
        #expect(model.headerTitle(0) == "nombre")
        #expect(model.headerTitle(1) == "B")
        model.setHeader(false)
        #expect(model.headerTitle(0) == "A")
        #expect(ViewerCopy.columnLetter(25) == "Z")
        #expect(ViewerCopy.columnLetter(26) == "AA")
    }
}
