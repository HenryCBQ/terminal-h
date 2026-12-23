import Foundation
import Testing

@testable import TerminalCore

struct FileLoadPlanTests {
    @Test func onlyLargeTextFilesAreTruncated() {
        let large = FileLoadPlan.largeFileThreshold + 1
        #expect(FileLoadPlan.plan(fileSize: large, isTextual: true).isTruncated)
        #expect(FileLoadPlan.plan(fileSize: large, isTextual: true).readLength == FileLoadPlan.truncatedLength)
        #expect(!FileLoadPlan.plan(fileSize: large, isTextual: false).isTruncated)
        #expect(!FileLoadPlan.plan(fileSize: FileLoadPlan.largeFileThreshold, isTextual: true).isTruncated)
    }

    @Test func truncatedReadsStopAtTheLastWholeLine() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("big.log", text: "uno\ndos\ntres")
        let data = try FileLoadPlan.read(file, plan: FileLoadPlan(readLength: 10, isTruncated: true))
        #expect(String(data: data, encoding: .utf8) == "uno\ndos\n")
        let whole = try FileLoadPlan.read(file, plan: FileLoadPlan(readLength: nil, isTruncated: false))
        #expect(whole.count == 12)
        #expect(FileLoadPlan.sample(of: file, length: 5).count == 5)
        #expect(FileLoadPlan.sample(of: file, length: 100).count == 12)
    }

    @Test func aCutInTheMiddleOfACharacterIsTrimmed() {
        #expect(FileLoadPlan.wholeLines(of: Data("añ".utf8).dropLast()) == Data("a".utf8))
        #expect(FileLoadPlan.wholeLines(of: Data("añ".utf8)) == Data("añ".utf8))
        #expect(FileLoadPlan.wholeLines(of: Data("a😀".utf8).dropLast()) == Data("a".utf8))
    }
}
