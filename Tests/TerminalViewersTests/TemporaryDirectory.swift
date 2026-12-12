import Foundation

struct TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("terminal-h-viewers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String, data: Data) throws -> URL {
        let file = url.appendingPathComponent(name)
        try data.write(to: file)
        return file
    }

    func file(_ name: String, text: String) throws -> URL {
        try file(name, data: Data(text.utf8))
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
