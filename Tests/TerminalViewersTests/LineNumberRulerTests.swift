import AppKit
import Testing

@testable import TerminalViewers

@MainActor
struct LineNumberRulerTests {
    @Test func paintsOnlyInsideItsOwnBounds() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let textView = CodeTextView(frame: scrollView.bounds)
        scrollView.documentView = textView
        let ruler = LineNumberRuler(textView: textView, scrollView: scrollView)
        #expect(ruler.clipsToBounds)
    }
}
