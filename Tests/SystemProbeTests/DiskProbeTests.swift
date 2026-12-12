import Testing
@testable import SystemProbe

struct DiskProbeTests {
    @Test func listsTheRootVolumeFirst() throws {
        let volumes = DiskProbe.volumes()
        let root = try #require(volumes.first)
        #expect(root.mountPath == "/")
        #expect(root.total > root.available)
        #expect(!root.name.isEmpty)
    }

    @Test func listsEachMountOnce() {
        let paths = DiskProbe.volumes().map(\.mountPath)
        #expect(Set(paths).count == paths.count)
        #expect(!paths.contains { $0.hasPrefix("/System/Volumes/") })
    }
}
