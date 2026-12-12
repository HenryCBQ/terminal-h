import Foundation

struct AppBundle: Hashable {
    private static let bundleSuffix = ".app"
    private static let executableFolder = "/Contents/MacOS/"

    let path: String
    let name: String

    static func containing(executable: String) -> AppBundle? {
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

    func isMainExecutable(_ executable: String) -> Bool {
        let prefix = path + Self.executableFolder
        guard executable.hasPrefix(prefix) else { return false }
        let rest = executable.dropFirst(prefix.count)
        return !rest.isEmpty && !rest.contains("/")
    }

    private static func isBundleComponent(_ component: Substring) -> Bool {
        component.count > bundleSuffix.count && component.lowercased().hasSuffix(bundleSuffix)
    }
}
