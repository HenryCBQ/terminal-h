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

    static func mustRevealInsteadOfOpening(_ link: URL, readingHeader: Bool = true) -> Bool {
        let url = URL(fileURLWithPath: link.resolvingSymlinksInPath().path)
        let fileExtension = url.pathExtension.lowercased()
        if launchingExtensions.contains(fileExtension) { return true }
        let values = try? url.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey])
        if values?.isPackage == true || values?.isAliasFile == true { return true }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return false }
        if isDirectory.boolValue { return false }
        if readingHeader, startsLikeAProgram(header(of: url)) { return true }
        guard !ViewerKind.passiveExtensions.contains(fileExtension) else { return false }
        return FileManager.default.isExecutableFile(atPath: url.path)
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
