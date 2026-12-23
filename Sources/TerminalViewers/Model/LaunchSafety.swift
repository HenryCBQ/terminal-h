import AppKit

enum LaunchSafety {
    static let machOMagics: Set<UInt32> = [
        0xFEED_FACE, 0xFEED_FACF, 0xCEFA_EDFE, 0xCFFA_EDFE, 0xCAFE_BABE, 0xBEBA_FECA, 0xCAFE_BABF, 0xBFBA_FECA,
    ]
    static let launchingExtensions: Set<String> = [
        "app", "command", "tool", "terminal", "pkg", "mpkg", "workflow", "action", "prefpane", "saver", "qlgenerator",
        "osax", "kext", "bundle", "plugin", "appex", "scpt", "scptd", "applescript", "jar", "inetloc", "webloc",
        "fileloc",
    ]
    static let shebang: [UInt8] = [UInt8(ascii: "#"), UInt8(ascii: "!")]

    static func mustRevealInsteadOfOpening(_ url: URL) -> Bool {
        if launchingExtensions.contains(url.pathExtension.lowercased()) { return true }
        let fresh = URL(fileURLWithPath: url.path)
        if (try? fresh.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { return true }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return false }
        if isDirectory.boolValue { return false }
        if FileManager.default.isExecutableFile(atPath: url.path) { return true }
        return startsLikeAProgram(header(of: url))
    }

    static func open(_ url: URL) {
        if mustRevealInsteadOfOpening(url) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    static func startsLikeAProgram(_ header: Data) -> Bool {
        if header.starts(with: shebang) { return true }
        guard header.count >= 4 else { return false }
        let bytes = Array(header.prefix(4))
        let magic = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
        return machOMagics.contains(magic)
    }

    private static func header(of url: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) ?? Data()
    }
}
