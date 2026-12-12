import Foundation
import Testing
@testable import TerminalEngine

struct LinkDetectorTests {
    private func cells(_ text: String) -> [VTCell] {
        text.map {
            VTCell(text: String($0), foreground: VTColor(red: 0, green: 0, blue: 0), background: nil, attributes: [])
        }
    }

    @Test func findsTheURLUnderTheColumn() {
        let row = cells("ver https://example.com/a?b=1 ahora")
        #expect(VTLinkDetector.url(in: row, column: 10)?.absoluteString == "https://example.com/a?b=1")
        #expect(VTLinkDetector.url(in: row, column: 2) == nil)
        #expect(VTLinkDetector.url(in: row, column: 31) == nil)
    }

    @Test func trimsTrailingPunctuationAndUnbalancedParentheses() {
        #expect(VTLinkDetector.url(in: cells("(https://a.dev/x)."), column: 5)?.absoluteString == "https://a.dev/x")
        #expect(
            VTLinkDetector.url(in: cells("https://es.wikipedia.org/wiki/Swift_(lenguaje)"), column: 3)?.absoluteString
                == "https://es.wikipedia.org/wiki/Swift_(lenguaje)")
    }

    @Test func barewwwGetsHTTPS() {
        #expect(
            VTLinkDetector.url(in: cells("www.ghostty.org"), column: 0)?.absoluteString == "https://www.ghostty.org")
    }
}
