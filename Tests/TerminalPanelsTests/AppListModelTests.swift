import Testing

@testable import SystemProbe
@testable import TerminalPanels

struct AppListModelTests {
    private let apps = [
        InstalledApp(name: "Calculadora", bundleIdentifier: "com.apple.calculator", version: "11.0", path: "/A/C.app"),
        InstalledApp(name: "Safari", bundleIdentifier: "com.apple.Safari", version: "18.0", path: "/A/S.app"),
    ]
    private let packages = [
        BrewPackage(name: "zig", version: "0.14.0", isCask: false),
        BrewPackage(name: "ghostty", version: "1.1", isCask: true),
        BrewPackage(name: "git", version: "2.47", isCask: false),
    ]

    @Test func groupsAppsThenHomebrewWithFormulaeFirst() {
        let rows = AppListModel.rows(apps: apps, packages: packages, filter: "")
        #expect(rows.count == 7)
        #expect(rows.first == .header(.applications, count: 2))
        #expect(rows[3] == .header(.homebrew, count: 3))
        #expect(rows.suffix(3) == [.brew(packages[2]), .brew(packages[0]), .brew(packages[1])])
    }

    @Test func filtersByNameOrBundleIdentifier() {
        let rows = AppListModel.rows(apps: apps, packages: packages, filter: "calculator")
        #expect(rows == [.header(.applications, count: 1), .app(apps[0])])
        let accentless = AppListModel.rows(apps: apps, packages: [], filter: "CALCULADORA")
        #expect(accentless.count == 2)
    }

    @Test func dropsEmptyGroups() {
        #expect(
            AppListModel.rows(apps: apps, packages: packages, filter: "gi") == [
                .header(.homebrew, count: 1), .brew(packages[2]),
            ])
        #expect(AppListModel.rows(apps: [], packages: [], filter: "").isEmpty)
    }

    @Test func buildsUpgradeCommands() {
        #expect(AppListModel.upgradeCommand(for: packages[0]) == "brew upgrade zig")
        #expect(AppListModel.upgradeCommand(for: packages[1]) == "brew upgrade --cask ghostty")
    }
}
