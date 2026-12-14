import Foundation
import Testing

@testable import TerminalViewers

struct LaunchSafetyTests {
    @Test func machOAndScriptsAreRevealedInsteadOfOpened() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let machO = try directory.file("herramienta", data: Data([0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00]))
        let script = try directory.file("instalar", text: "#!/bin/sh\necho hola\n")
        let data = try directory.file("datos.bin", data: Data([0x00, 0x01, 0x02, 0x03]))
        #expect(LaunchSafety.mustRevealInsteadOfOpening(machO))
        #expect(LaunchSafety.mustRevealInsteadOfOpening(script))
        #expect(!LaunchSafety.mustRevealInsteadOfOpening(data))
    }

    @Test func executablePermissionIsEnough() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("programa", data: Data([0x00, 0x01]))
        #expect(!LaunchSafety.mustRevealInsteadOfOpening(file))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        #expect(LaunchSafety.mustRevealInsteadOfOpening(file))
    }

    @Test func launcherExtensionsAreRevealed() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        #expect(LaunchSafety.mustRevealInsteadOfOpening(try directory.file("correr.command", text: "ls")))
        #expect(LaunchSafety.mustRevealInsteadOfOpening(try directory.file("instalador.pkg", data: Data([1]))))
        #expect(!LaunchSafety.mustRevealInsteadOfOpening(try directory.file("foto.psd", data: Data([1]))))
    }

    @Test func universalAndFatHeadersCount() {
        #expect(LaunchSafety.startsLikeAProgram(Data([0xCA, 0xFE, 0xBA, 0xBE])))
        #expect(LaunchSafety.startsLikeAProgram(Data([0xFE, 0xED, 0xFA, 0xCF])))
        #expect(!LaunchSafety.startsLikeAProgram(Data([0x7F, 0x45])))
    }
}
