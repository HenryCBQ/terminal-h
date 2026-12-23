import AppKit
import PDFKit
import TerminalCore
import Testing

@testable import TerminalViewers

@MainActor
struct ViewerZoomTests {
    private let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
    private let folder: TemporaryDirectory

    init() throws { folder = try TemporaryDirectory() }

    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: UUID().uuidString)) }

    private func open(_ file: URL, defaults: UserDefaults) async throws -> FileViewerController {
        let controller = FileViewerController(url: file, line: nil, palette: .midnight, font: font, defaults: defaults)
        controller.view.frame = NSRect(x: 0, y: 0, width: 1400, height: 900)
        let deadline = Date().addingTimeInterval(5)
        while controller.kindDescription == ViewerCopy.loading && Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        controller.view.layoutSubtreeIfNeeded()
        return controller
    }

    private func first<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }

    @Test func textLevelsMoveOneStepAndStopAtTheEnds() {
        #expect(ViewerZoom.textScale(after: .zoomIn, from: 1) == 1.1)
        #expect(ViewerZoom.textScale(after: .zoomOut, from: 1) == 0.9)
        #expect(ViewerZoom.textScale(after: .zoomIn, from: 3) == 3)
        #expect(ViewerZoom.textScale(after: .zoomOut, from: 0.5) == 0.5)
        #expect(ViewerZoom.textScale(after: .scale(0.75), from: 2) == 0.75)
        #expect(ViewerZoom.textScale(after: .zoomIn, from: 0.75) == 0.8)
        #expect(ViewerZoom.textScale(after: .reset, from: 2) == 1)
    }

    @Test func textZoomScalesTheEditorAndIsRemembered() async throws {
        let store = try defaults()
        let file = folder.url.appendingPathComponent("a.txt")
        try Data("hola".utf8).write(to: file)
        let controller = try await open(file, defaults: store)
        let editor = try #require(first(NSTextView.self, in: controller.view))
        #expect(editor.font?.pointSize == 15)
        #expect(controller.zoom(.scale(2)))
        #expect(editor.font?.pointSize == 30)
        let next = try await open(file, defaults: store)
        #expect(first(NSTextView.self, in: next.view)?.font?.pointSize == 30)
        #expect(next.zoom(.reset))
        #expect(first(NSTextView.self, in: next.view)?.font?.pointSize == 15)
    }

    @Test func aPDFOpensFittedAndZoomsBothWays() async throws {
        let document = PDFDocument()
        let page = try #require(
            PDFPage(image: NSImage(size: NSSize(width: 300, height: 400), flipped: false) { _ in true }))
        document.insert(page, at: 0)
        let file = folder.url.appendingPathComponent("a.pdf")
        #expect(document.write(to: file))
        let controller = try await open(file, defaults: try defaults())
        let pdf = try #require(first(PDFView.self, in: controller.view))
        #expect(pdf.autoScales)
        #expect(controller.zoom(.scale(1)))
        #expect(pdf.scaleFactor == 1)
        controller.zoom(.zoomIn)
        #expect(pdf.scaleFactor == 1.25)
        controller.zoom(.zoomOut)
        controller.zoom(.zoomOut)
        #expect(abs(pdf.scaleFactor - 0.8) < 0.001)
        controller.zoom(.reset)
        #expect(pdf.autoScales)
    }

    @Test func filesThatCannotBeShownLeaveZoomToTheApp() async throws {
        let file = folder.url.appendingPathComponent("a.bin")
        try Data([0, 1, 2, 0, 255, 0]).write(to: file)
        #expect(try await open(file, defaults: try defaults()).zoom(.zoomIn) == false)
    }

    @Test func markdownUsesTheWindowWidth() {
        #expect(MarkdownTextView.horizontalInset(for: 400) == 28)
        #expect(MarkdownTextView.horizontalInset(for: 1000) == 40)
        #expect(MarkdownTextView.horizontalInset(for: 3000) == 72)
        let fitted = MarkdownImageAttachment.fitted(NSSize(width: 1000, height: 500), width: 400)
        #expect(fitted.size == NSSize(width: 400, height: 200))
    }
}
