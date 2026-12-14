import Foundation

enum AtomicFileWriter {
    static let maximumLinkDepth = 32

    static func resolvedTarget(of url: URL) -> URL {
        var current = url.standardizedFileURL
        for _ in 0..<maximumLinkDepth {
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path) else {
                return current
            }
            current =
                URL(fileURLWithPath: destination, relativeTo: current.deletingLastPathComponent())
                .standardizedFileURL
        }
        return current
    }

    static func write(_ data: Data, to url: URL) throws {
        let target = resolvedTarget(of: url)
        let manager = FileManager.default
        guard manager.fileExists(atPath: target.path) else {
            try data.write(to: target, options: .atomic)
            return
        }
        let temporary = target.deletingLastPathComponent().appendingPathComponent(
            ".\(target.lastPathComponent).terminal-h-\(UUID().uuidString)")
        do {
            try data.write(to: temporary, options: .withoutOverwriting)
        } catch {
            try data.write(to: target)
            return
        }
        do {
            if let permissions = try manager.attributesOfItem(atPath: target.path)[.posixPermissions] {
                try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: temporary.path)
            }
            _ = try manager.replaceItemAt(target, withItemAt: temporary)
        } catch {
            try? manager.removeItem(at: temporary)
            throw error
        }
    }
}
