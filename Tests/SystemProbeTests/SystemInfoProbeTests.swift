import Foundation
import Testing

@testable import SystemProbe

struct SystemInfoProbeTests {
    @Test func summarizesTheMachine() {
        let summary = SystemInfoProbe.summary()
        #expect(summary.coreCount > 0)
        #expect(summary.uptime > 0)
        #expect(!summary.modelName.isEmpty)
        #expect(!summary.displayModelName.isEmpty)
        #expect(summary.osVersion.first?.isNumber == true)
        #expect(!summary.osVersion.hasPrefix("macOS"))
    }

    @Test func productNameIsReadableOrAbsent() {
        guard let name = SystemInfoProbe.productName() else { return }
        #expect(!name.isEmpty)
        #expect(!name.contains("\0"))
        #expect(name.hasPrefix("Mac") || name.hasPrefix("i"))
    }

    @Test func chipNameIsReadable() throws {
        let chip = try #require(SystemInfoProbe.chipName())
        #expect(!chip.isEmpty)
        #expect(chip == chip.trimmingCharacters(in: .whitespaces))
    }

    @Test func coreKindsMatchTheLevels() {
        let kinds = SystemInfoProbe.coreKinds()
        guard !kinds.isEmpty else { return }
        #expect(kinds.count == ProcessInfo.processInfo.activeProcessorCount)
        guard let levels = SystemInfoProbe.coreLevels() else { return }
        #expect(kinds.filter { $0 == .performance }.count == levels.performance)
        #expect(kinds.filter { $0 == .efficiency }.count == levels.efficiency)
    }

    @Test func coreLevelsAddUpToTheLogicalCores() {
        guard let levels = SystemInfoProbe.coreLevels() else { return }
        #expect(levels.performance > 0)
        #expect(levels.efficiency > 0)
        #expect(levels.performance + levels.efficiency == ProcessInfo.processInfo.activeProcessorCount)
    }
}
