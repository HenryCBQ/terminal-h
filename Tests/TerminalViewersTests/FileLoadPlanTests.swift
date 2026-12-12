import Foundation
import Testing

@testable import TerminalViewers

struct FileLoadPlanTests {
    @Test func onlyLargeTextFilesAreTruncated() {
        let large = FileLoadPlan.largeFileThreshold + 1
        #expect(FileLoadPlan.plan(fileSize: large, kind: .text(.plain)).isTruncated)
        #expect(
            FileLoadPlan.plan(fileSize: large, kind: .table(delimiter: nil)).readLength == FileLoadPlan.truncatedLength)
        #expect(!FileLoadPlan.plan(fileSize: large, kind: .pdf).isTruncated)
        #expect(!FileLoadPlan.plan(fileSize: FileLoadPlan.largeFileThreshold, kind: .json).isTruncated)
    }

    @Test func truncatedReadsStopAtTheLastWholeLine() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("big.log", text: "uno\ndos\ntres")
        let data = try FileLoadPlan.read(file, plan: FileLoadPlan(readLength: 10, isTruncated: true))
        #expect(String(data: data, encoding: .utf8) == "uno\ndos\n")
        let whole = try FileLoadPlan.read(file, plan: FileLoadPlan(readLength: nil, isTruncated: false))
        #expect(whole.count == 12)
        #expect(FileLoadPlan.sample(of: file).count == 12)
    }
}
