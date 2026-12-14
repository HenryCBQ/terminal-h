import AppKit

struct DecodedImage {
    let image: NSImage
    let pixelSize: NSSize
}

enum ImageDecoder {
    static let viewerMaximumPixelSize = 4096
    static let screenPointsPerInch: CGFloat = 72

    static func pixelSize(of url: URL) -> NSSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return properties(of: source).map(\.pixelSize)
    }

    static func decode(_ url: URL, maximumPixelSize: Int) -> DecodedImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
            CGImageSourceGetCount(source) > 0,
            let properties = properties(of: source)
        else { return nil }
        let original = properties.pixelSize
        let longest = Int(max(original.width, original.height))
        if CGImageSourceGetCount(source) > 1, longest <= maximumPixelSize, let animated = NSImage(contentsOf: url) {
            return DecodedImage(image: animated, pixelSize: original)
        }
        let thumbnailOptions =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, min(longest, maximumPixelSize)),
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions), image.width > 0,
            image.height > 0
        else { return nil }
        let pointScale = screenPointsPerInch / properties.dotsPerInch
        let size = NSSize(width: original.width * pointScale, height: original.height * pointScale)
        return DecodedImage(image: NSImage(cgImage: image, size: size), pixelSize: original)
    }

    private struct Properties {
        let pixelSize: NSSize
        let dotsPerInch: CGFloat
    }

    private static func properties(of source: CGImageSource) -> Properties? {
        guard let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = (values[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
            let height = (values[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, width > 0, height > 0
        else { return nil }
        let orientation = (values[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swapsAxes = (5...8).contains(orientation)
        let dpi = (values[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? Double(screenPointsPerInch)
        return Properties(
            pixelSize: swapsAxes ? NSSize(width: height, height: width) : NSSize(width: width, height: height),
            dotsPerInch: dpi > 0 ? CGFloat(dpi) : screenPointsPerInch)
    }
}
