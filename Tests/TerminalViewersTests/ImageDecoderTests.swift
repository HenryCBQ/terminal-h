import AppKit
import Testing

@testable import TerminalViewers

struct ImageDecoderTests {
    private func png(width: Int, height: Int) throws -> Data {
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test func largeImagesAreDownsampledButReportTheirRealSize() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("grande.png", data: try png(width: 3000, height: 1500))
        #expect(ImageDecoder.pixelSize(of: file) == NSSize(width: 3000, height: 1500))
        let decoded = try #require(ImageDecoder.decode(file, maximumPixelSize: 600))
        #expect(decoded.pixelSize == NSSize(width: 3000, height: 1500))
        let backing = try #require(decoded.image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(max(backing.width, backing.height) <= 600)
    }

    @Test func smallImagesKeepEveryPixel() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("chica.png", data: try png(width: 40, height: 20))
        let decoded = try #require(ImageDecoder.decode(file, maximumPixelSize: 4096))
        #expect(decoded.image.size == NSSize(width: 40, height: 20))
        let backing = try #require(decoded.image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(backing.width == 40)
    }

    @Test func nonImagesDoNotDecode() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let file = try directory.file("falsa.png", text: "no soy una imagen")
        #expect(ImageDecoder.decode(file, maximumPixelSize: 100) == nil)
    }
}
