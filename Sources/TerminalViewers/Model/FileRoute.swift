import Foundation
import TerminalCore

public enum FileRoute: Equatable {
    case viewer
    case defaultApp
    case finder

    static let unpackingExtensions: Set<String> = [
        "zip", "dmg", "iso", "img", "cdr", "sparseimage", "xip", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz",
        "zst", "7z", "rar", "cpgz", "cpio",
    ]

    public static func of(_ url: URL, using external: ExternalFiles) -> FileRoute {
        let target = url.resolvingSymlinksInPath()
        guard let access = FileAccess.of(target) else { return .viewer }
        let sample = access == .immediate ? FileLoadPlan.sample(of: target) : Data()
        switch ViewerKind.detect(fileName: url.lastPathComponent, sample: sample) {
        case .text, .json, .markdown, .table, .spreadsheet: return .viewer
        case .external, .binary: break
        }
        if unpackingExtensions.contains(target.pathExtension.lowercased()) { return .finder }
        if LaunchSafety.mustRevealInsteadOfOpening(target, readingHeader: access == .immediate) { return .finder }
        return external.hasOtherApp(for: target) ? .defaultApp : .viewer
    }

    public static func send(_ url: URL, using external: ExternalFiles) -> Bool {
        switch of(url, using: external) {
        case .viewer: return false
        case .defaultApp: external.open(url.resolvingSymlinksInPath())
        case .finder: external.reveal(url)
        }
        return true
    }
}

private enum FileAccess {
    case immediate
    case slow

    static func of(_ url: URL) -> FileAccess? {
        var info = stat()
        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        if info.st_flags & UInt32(SF_DATALESS) != 0 { return .slow }
        let isLocal = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal
        return isLocal == false ? .slow : .immediate
    }
}
