import Darwin
import Foundation

enum FileTreeWalk {
    enum Kind {
        case directory
        case file
    }

    enum Visit {
        case proceed
        case skipChildren
        case stop
    }

    struct Entry {
        let kind: Kind
        let level: Int
        let path: String
        let name: String
        let allocatedBytes: Int64
    }

    @discardableResult
    static func walk(_ root: String, readsSizes: Bool, visit: (Entry) -> Visit) -> Bool {
        guard let rootCopy = strdup(root) else { return false }
        defer { free(rootCopy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        let options = FTS_PHYSICAL | FTS_COMFOLLOW | FTS_NOCHDIR | (readsSizes ? 0 : FTS_NOSTAT)
        guard let stream = fts_open(&arguments, options, nil) else { return false }
        defer { fts_close(stream) }
        while let pointer = fts_read(stream) {
            let entry = pointer.pointee
            let kind: Kind
            switch Int32(entry.fts_info) {
            case FTS_D:
                kind = .directory
            case FTS_F, FTS_NSOK, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
                kind = .file
            case FTS_DP, FTS_DC, FTS_DNR, FTS_ERR, FTS_NS, FTS_DOT:
                continue
            default:
                continue
            }
            guard entry.fts_level > 0 else { continue }
            let path = String(cString: entry.fts_path)
            var bytes: Int64 = 0
            if readsSizes, kind == .file, Int32(entry.fts_info) == FTS_F, let stat = entry.fts_statp {
                bytes = Int64(stat.pointee.st_blocks) * 512
            }
            let visited = Entry(
                kind: kind, level: Int(entry.fts_level), path: path,
                name: (path as NSString).lastPathComponent, allocatedBytes: bytes)
            switch visit(visited) {
            case .proceed:
                break
            case .skipChildren:
                if kind == .directory { fts_set(stream, pointer, FTS_SKIP) }
            case .stop:
                return true
            }
        }
        return true
    }
}
