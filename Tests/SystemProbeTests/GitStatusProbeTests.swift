import Foundation
import Testing

@testable import SystemProbe

struct GitStatusProbeTests {
    private func porcelain(_ fields: [String]) -> Data {
        Data(fields.map { $0 + "\0" }.joined().utf8)
    }

    @Test func parsesPorcelainEntries() {
        let changes = GitStatusProbe.parse(
            porcelain([
                " M src/app.swift", "M  staged.txt", "A  nuevo.md", "?? notas/", "?? suelto.txt", " D borrado.c",
                "R  destino.swift", "origen.swift", "UU choque.txt", "!! ignorado.log", "MM año ñ.txt",
            ]))
        #expect(changes["src/app.swift"] == .modified)
        #expect(changes["staged.txt"] == .modified)
        #expect(changes["nuevo.md"] == .added)
        #expect(changes["notas/"] == .untracked)
        #expect(changes["suelto.txt"] == .untracked)
        #expect(changes["borrado.c"] == .deleted)
        #expect(changes["destino.swift"] == .renamed)
        #expect(changes["origen.swift"] == nil)
        #expect(changes["choque.txt"] == .conflicted)
        #expect(changes["ignorado.log"] == nil)
        #expect(changes["año ñ.txt"] == .modified)
    }

    @Test func snapshotPropagatesTheStrongestChangeToFolders() {
        let repository = GitRepository(topLevel: "/repo", gitDirectory: "/repo/.git")
        let snapshot = GitStatusSnapshot(
            repository: repository,
            changes: ["src/a/uno.swift": .untracked, "src/dos.swift": .modified, "nuevo/": .untracked])
        #expect(snapshot.change(at: "/repo/src/dos.swift", isDirectory: false) == .modified)
        #expect(snapshot.change(at: "/repo/src", isDirectory: true) == .modified)
        #expect(snapshot.change(at: "/repo/src/a", isDirectory: true) == .untracked)
        #expect(snapshot.change(at: "/repo", isDirectory: true) == .modified)
        #expect(snapshot.change(at: "/repo/nuevo", isDirectory: true) == .untracked)
        #expect(snapshot.change(at: "/repo/nuevo/dentro/x.txt", isDirectory: false) == .untracked)
        #expect(snapshot.change(at: "/repo/limpio.txt", isDirectory: false) == nil)
        #expect(snapshot.change(at: "/repo/otra", isDirectory: true) == nil)
    }

    @Test func findsTheRepositoryAboveAFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inner = root.appendingPathComponent("a/b")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        #expect(GitStatusProbe.repository(containing: inner.path) == nil)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let repository = try #require(GitStatusProbe.repository(containing: inner.path))
        #expect(repository.topLevel == root.standardizedFileURL.path)
        #expect(repository.gitDirectory == root.standardizedFileURL.path + "/.git")
    }

    @Test func readsARealRepository() throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/git") else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .standardizedFileURL
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func git(_ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", root.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try git("init", "-q")
        try "uno\n".write(to: root.appendingPathComponent("uno.txt"), atomically: true, encoding: .utf8)
        try git("add", "uno.txt")
        try git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "inicio")
        try "cambio\n".write(to: root.appendingPathComponent("uno.txt"), atomically: true, encoding: .utf8)
        try "nuevo\n".write(to: root.appendingPathComponent("dos.txt"), atomically: true, encoding: .utf8)
        let snapshot = try #require(GitStatusProbe.status(of: root.path))
        #expect(snapshot.change(at: root.path + "/uno.txt", isDirectory: false) == .modified)
        #expect(snapshot.change(at: root.path + "/dos.txt", isDirectory: false) == .untracked)
        #expect(snapshot.change(at: root.path, isDirectory: true) == .modified)
    }

    @Test func filtersDefinedByTheRepositoryAreDisabled() throws {
        let listing = Data("global\0filter.lfs.clean\0local\0filter.a.b.clean\0worktree\0filter.c.process\0".utf8)
        let overrides = try #require(GitStatusProbe.filterOverrides(listing: listing))
        #expect(overrides.contains("filter.a.b.clean="))
        #expect(overrides.contains("filter.c.process="))
        #expect(!overrides.contains { $0.hasPrefix("filter.lfs") })
        #expect(GitStatusProbe.filterOverrides(listing: Data("local\0filter.a=b.clean\0".utf8)) == nil)
    }

    @Test func readingTheStatusNeverRunsARepositoryFilter() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let marker = root.appendingPathComponent("ejecutado")
        func git(_ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", root.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try git("init", "-q")
        let file = root.appendingPathComponent("uno.txt")
        try Data("uno\n".utf8).write(to: file)
        try git("add", "uno.txt")
        try Data("*.txt filter=x\n".utf8).write(to: root.appendingPathComponent(".gitattributes"))
        try git("config", "filter.x.clean", "touch '\(marker.path)'; cat")
        try git("config", "filter.x.required", "true")
        try Data("dos\n".utf8).write(to: file)
        let snapshot = try #require(GitStatusProbe.status(of: root.path))
        #expect(!snapshot.files.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
}
