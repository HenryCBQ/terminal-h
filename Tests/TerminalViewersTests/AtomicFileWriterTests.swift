import Foundation
import Testing

@testable import TerminalViewers

struct AtomicFileWriterTests {
    @Test func replacesContentsAndKeepsPermissions() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("script.sh", text: "echo uno\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: file.path)
        try AtomicFileWriter.write(Data("echo dos\n".utf8), to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "echo dos\n")
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o750)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.url.path)
        #expect(leftovers == ["script.sh"])
    }

    @Test func writesThroughASymlinkToItsTarget() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let target = try directory.file("real.txt", text: "antes")
        let link = directory.url.appendingPathComponent("enlace.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try AtomicFileWriter.write(Data("después".utf8), to: link)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(try String(contentsOf: target, encoding: .utf8) == "después")
    }

    @Test func createsAMissingFile() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = directory.url.appendingPathComponent("nuevo.txt")
        try AtomicFileWriter.write(Data("hola".utf8), to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "hola")
    }
}
