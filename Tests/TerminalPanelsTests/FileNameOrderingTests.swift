import Foundation
import Testing

@testable import TerminalPanels

struct FileNameOrderingTests {
    private func entry(_ name: String, directory: Bool = false, package: Bool = false) -> FileEntry {
        FileEntry(
            name: name, url: URL(fileURLWithPath: "/tmp/\(name)"), isDirectory: directory, isPackage: package)
    }

    @Test func sortsNumbersNaturally() {
        let names = ["file10.txt", "file2.txt", "file1.txt"].map { entry($0) }
        #expect(FileNameOrdering.sorted(names).map(\.name) == ["file1.txt", "file2.txt", "file10.txt"])
    }

    @Test func ignoresCase() {
        let names = ["beta", "Alpha", "gamma", "Delta"].map { entry($0) }
        #expect(FileNameOrdering.sorted(names).map(\.name) == ["Alpha", "beta", "Delta", "gamma"])
    }

    @Test func putsDirectoriesFirst() {
        let sorted = FileNameOrdering.sorted([
            entry("a.txt"), entry("zeta", directory: true), entry("Beta", directory: true),
        ])
        #expect(sorted.map(\.name) == ["Beta", "zeta", "a.txt"])
    }

    @Test func treatsPackagesAsFiles() {
        let sorted = FileNameOrdering.sorted([entry("Zed.app", directory: true, package: true), entry("notes.md")])
        #expect(sorted.map(\.name) == ["notes.md", "Zed.app"])
        #expect(sorted.last?.isExpandable == false)
    }

    @Test func breaksTiesDeterministically() {
        #expect(
            FileNameOrdering.areInIncreasingOrder("Readme", "readme")
                != FileNameOrdering.areInIncreasingOrder("readme", "Readme"))
    }
}
