import Testing
@testable import SystemProbe

struct HomebrewInventoryTests {
    @Test func keepsTheLastVersionOfEachLine() {
        let output = "git 2.47.0\nnode 22.1.0 22.2.0\n\n  \nlonely\n"
        #expect(
            HomebrewInventory.parse(versionsOutput: output, isCask: false) == [
                BrewPackage(name: "git", version: "2.47.0", isCask: false),
                BrewPackage(name: "node", version: "22.2.0", isCask: false),
            ])
    }

    @Test func marksCasks() {
        #expect(
            HomebrewInventory.parse(versionsOutput: "firefox 133.0", isCask: true) == [
                BrewPackage(name: "firefox", version: "133.0", isCask: true)
            ])
    }

    @Test func prefersAppleSiliconPrefix() {
        #expect(HomebrewInventory.executable { _ in true } == "/opt/homebrew/bin/brew")
        #expect(HomebrewInventory.executable { $0.hasPrefix("/usr/local") } == "/usr/local/bin/brew")
        #expect(HomebrewInventory.executable { _ in false } == nil)
    }
}
