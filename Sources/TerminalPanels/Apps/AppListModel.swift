import Foundation
import SystemProbe

enum AppListGroup: Equatable {
    case applications, homebrew
}

enum AppListRow: Equatable {
    case header(AppListGroup, count: Int)
    case app(InstalledApp)
    case brew(BrewPackage)

    var isHeader: Bool {
        if case .header = self { return true }
        return false
    }
}

enum AppListModel {
    static func rows(apps: [InstalledApp], packages: [BrewPackage], filter: String) -> [AppListRow] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        let matchingApps = apps.filter { matches($0, query: query) }
        let matchingPackages = packages.filter { matches($0, query: query) }.sorted(by: areInIncreasingOrder)
        var rows: [AppListRow] = []
        if !matchingApps.isEmpty {
            rows.append(.header(.applications, count: matchingApps.count))
            rows += matchingApps.map(AppListRow.app)
        }
        if !matchingPackages.isEmpty {
            rows.append(.header(.homebrew, count: matchingPackages.count))
            rows += matchingPackages.map(AppListRow.brew)
        }
        return rows
    }

    static func matches(_ app: InstalledApp, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return contains(app.name, query) || app.bundleIdentifier.map { contains($0, query) } == true
    }

    static func matches(_ package: BrewPackage, query: String) -> Bool {
        query.isEmpty || contains(package.name, query)
    }

    static func upgradeCommand(for package: BrewPackage) -> String {
        package.isCask ? "brew upgrade --cask \(package.name)" : "brew upgrade \(package.name)"
    }

    private static func areInIncreasingOrder(_ lhs: BrewPackage, _ rhs: BrewPackage) -> Bool {
        if lhs.isCask != rhs.isCask { return !lhs.isCask }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    private static func contains(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
