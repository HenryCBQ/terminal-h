import Foundation

public struct AppBundle: Hashable, Sendable {
    private static let bundleSuffix = ".app"
    private static let executableFolder = "/Contents/MacOS/"

    public let path: String
    public let name: String

    public init(path: String, name: String) {
        self.path = path
        self.name = name
    }

    public static func containing(executable: String) -> AppBundle? {
        guard executable.hasPrefix("/") else { return nil }
        let components = executable.split(separator: "/", omittingEmptySubsequences: false)
        guard
            let index = components.indices.first(where: { index in
                index < components.count - 1 && isBundleComponent(components[index])
            })
        else { return nil }
        let path = components[...index].joined(separator: "/")
        let name = String(components[index].dropLast(bundleSuffix.count))
        return AppBundle(path: path, name: name)
    }

    public func isMainExecutable(_ executable: String) -> Bool {
        let prefix = path + Self.executableFolder
        guard executable.hasPrefix(prefix) else { return false }
        let rest = executable.dropFirst(prefix.count)
        return !rest.isEmpty && !rest.contains("/")
    }

    private static func isBundleComponent(_ component: Substring) -> Bool {
        component.count > bundleSuffix.count && component.lowercased().hasSuffix(bundleSuffix)
    }
}

public final class AppBundleCache {
    private enum Lookup {
        case found(AppBundle)
        case none
    }

    private var lookups: [String: Lookup] = [:]
    private var usedThisRound: Set<String> = []

    public init() {}

    public var count: Int { lookups.count }

    public func bundle(containing executable: String) -> AppBundle? {
        usedThisRound.insert(executable)
        if let cached = lookups[executable] {
            switch cached {
            case .found(let bundle): return bundle
            case .none: return nil
            }
        }
        let bundle = AppBundle.containing(executable: executable)
        lookups[executable] = bundle.map(Lookup.found) ?? Lookup.none
        return bundle
    }

    public func forgetUnused() {
        lookups = lookups.filter { usedThisRound.contains($0.key) }
        usedThisRound.removeAll(keepingCapacity: true)
    }
}
