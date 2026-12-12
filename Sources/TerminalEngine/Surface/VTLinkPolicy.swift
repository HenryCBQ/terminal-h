import Foundation

enum VTLinkAction: Equatable {
    case open
    case file
    case reject
}

enum VTLinkPolicy {
    static let openableSchemes: Set<String> = ["http", "https", "mailto"]

    static func action(for url: URL) -> VTLinkAction {
        guard let scheme = url.scheme?.lowercased() else { return .reject }
        if openableSchemes.contains(scheme) { return .open }
        if scheme == "file", !url.path.isEmpty { return .file }
        return .reject
    }

}
