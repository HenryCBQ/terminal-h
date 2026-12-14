import Foundation

public enum MarkdownLinkTarget: Equatable, Sendable {
    case web(URL)
    case anchor(String)
    case file(URL, anchor: String?)
    case unsupported
}

public enum MarkdownLink {
    private static let webSchemes: Set<String> = ["http", "https", "mailto"]

    public static func target(of link: URL, document: URL?) -> MarkdownLinkTarget {
        if let scheme = link.scheme?.lowercased() {
            if webSchemes.contains(scheme) { return .web(link) }
            guard scheme == "file", !link.path.isEmpty else { return .unsupported }
            return .file(URL(fileURLWithPath: link.path).standardizedFileURL, anchor: nonEmpty(link.fragment))
        }
        let raw = link.relativeString
        let parts = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let encodedPath = parts.first.map(String.init) ?? ""
        let fragment = parts.count > 1 ? decoded(String(parts[1])) : nil
        let path = decoded(encodedPath)
        if path.isEmpty {
            guard let fragment = nonEmpty(fragment) else { return .unsupported }
            return .anchor(fragment)
        }
        let file: URL
        if path.hasPrefix("/") {
            file = URL(fileURLWithPath: path)
        } else if path.hasPrefix("~/") {
            file = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
        } else if let document {
            file = URL(fileURLWithPath: path, relativeTo: document.deletingLastPathComponent())
        } else {
            return .unsupported
        }
        return .file(file.standardizedFileURL, anchor: nonEmpty(fragment))
    }

    public static func slug(_ heading: String) -> String {
        var result = ""
        for scalar in heading.lowercased().unicodeScalars {
            if scalar == " " {
                result.append("-")
            } else if scalar == "-" || scalar == "_" || CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    public static func uniqueSlugs(_ headings: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return headings.map { heading in
            let base = slug(heading)
            guard let count = seen[base] else {
                seen[base] = 1
                return base
            }
            seen[base] = count + 1
            return "\(base)-\(count)"
        }
    }

    private static func decoded(_ text: String) -> String {
        text.removingPercentEncoding ?? text
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
