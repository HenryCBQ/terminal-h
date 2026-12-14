import Foundation
import TerminalCore

enum BinarySniffer {
    static let sniffLength = 8 * 1024

    static func isBinary(_ data: Data) -> Bool {
        if TextFileCodec.utf16ByteOrder(of: data) != nil { return false }
        return data.prefix(sniffLength).contains(0)
    }
}
