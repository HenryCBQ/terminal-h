import Foundation
import Testing
@testable import SystemProbe

struct AppInventoryTests {
    private func makeApp(_ name: String, in folder: URL, plist: [String: Any]) throws {
        let contents = folder.appendingPathComponent("\(name).app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func scansBundlesAndOneLevelOfSubfolders() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeApp(
            "Zeta", in: root,
            plist: ["CFBundleName": "zeta", "CFBundleIdentifier": "test.zeta", "CFBundleShortVersionString": "2.1"])
        try makeApp(
            "Alpha", in: root.appendingPathComponent("Suite"),
            plist: ["CFBundleDisplayName": "Alpha Pro", "CFBundleName": "Alpha"])
        try makeApp("Hidden", in: root.appendingPathComponent("Suite/Deeper"), plist: [:])
        try makeApp("Bare", in: root, plist: [:])

        let apps = AppInventory.scan([root, root])

        #expect(apps.map(\.name) == ["Alpha Pro", "Bare", "zeta"])
        let zeta = try #require(apps.last)
        #expect(zeta.bundleIdentifier == "test.zeta")
        #expect(zeta.version == "2.1")
        #expect(zeta.path.hasSuffix("/Zeta.app"))
        #expect(apps.first?.version == nil)
    }

    @Test func aMissingFolderHasNoApps() {
        let missing = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        #expect(AppInventory.scan([missing]).isEmpty)
    }

    @Test func measuresAllocatedSize() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(repeating: 7, count: 10_000).write(to: root.appendingPathComponent("a.bin"))
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 5_000).write(to: root.appendingPathComponent("sub/b.bin"))
        #expect(AppInventory.size(of: root.path) >= 15_000)
        #expect(AppInventory.size(of: root.appendingPathComponent("missing").path) == 0)
    }

    @Test func defaultDirectoriesIncludeTheSystemApplications() {
        #expect(AppInventory.defaultDirectories.map(\.path).contains("/System/Applications"))
    }
}
