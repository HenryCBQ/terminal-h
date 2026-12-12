import AppKit

let canvas: CGFloat = 1024
let tileInset: CGFloat = 100
let tileRadius: CGFloat = 185
let output = CommandLine.arguments.dropFirst().first ?? "icon.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

let tile = CGRect(x: tileInset, y: tileInset, width: canvas - 2 * tileInset, height: canvas - 2 * tileInset)
let tilePath = CGPath(roundedRect: tile, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x000000, 0.45))
context.addPath(tilePath)
context.setFillColor(color(0x15171C))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(tilePath)
context.clip()
let background = CGGradient(
    colorsSpace: space, colors: [color(0x232838), color(0x121419)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(
    background, start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
let glow = CGGradient(
    colorsSpace: space, colors: [color(0x7FB4FF, 0.22), color(0x7FB4FF, 0)] as CFArray, locations: [0, 1])!
context.drawRadialGradient(
    glow, startCenter: CGPoint(x: tile.midX - 40, y: tile.midY + 10), startRadius: 0,
    endCenter: CGPoint(x: tile.midX - 40, y: tile.midY + 10), endRadius: 420, options: [])
context.restoreGState()

context.saveGState()
context.addPath(tilePath)
context.setStrokeColor(color(0xFFFFFF, 0.09))
context.setLineWidth(4)
context.strokePath()
context.restoreGState()

let accent = CGGradient(
    colorsSpace: space, colors: [color(0x9CC6FF), color(0x6A8DFF)] as CFArray, locations: [0, 1])!

func strokeWithAccent(_ path: CGPath, width: CGFloat) {
    context.saveGState()
    context.addPath(path)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()
    let box = path.boundingBoxOfPath.insetBy(dx: -width, dy: -width)
    context.drawLinearGradient(
        accent, start: CGPoint(x: box.minX, y: box.maxY), end: CGPoint(x: box.maxX, y: box.minY), options: [])
    context.restoreGState()
}

let stroke: CGFloat = 64
let opticalShift: CGFloat = -30
context.translateBy(x: opticalShift, y: 0)
let chevron = CGMutablePath()
chevron.move(to: CGPoint(x: 268, y: 640))
chevron.addLine(to: CGPoint(x: 398, y: 512))
chevron.addLine(to: CGPoint(x: 268, y: 384))
strokeWithAccent(chevron, width: stroke)

let letter = CGMutablePath()
letter.move(to: CGPoint(x: 500, y: 712))
letter.addLine(to: CGPoint(x: 500, y: 336))
letter.move(to: CGPoint(x: 500, y: 490))
letter.addCurve(
    to: CGPoint(x: 694, y: 474), control1: CGPoint(x: 530, y: 590), control2: CGPoint(x: 694, y: 600))
letter.addLine(to: CGPoint(x: 694, y: 336))
context.saveGState()
context.addPath(letter)
context.setStrokeColor(color(0xEEF1F6))
context.setLineWidth(stroke)
context.setLineCap(.round)
context.setLineJoin(.round)
context.strokePath()
context.restoreGState()

let cursor = CGRect(x: 760, y: 304, width: 66, height: 26)
context.setFillColor(color(0x7FB4FF))
context.addPath(CGPath(roundedRect: cursor, cornerWidth: 13, cornerHeight: 13, transform: nil))
context.fillPath()

let image = context.makeImage()!
let destination = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: output) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
CGImageDestinationFinalize(destination)
