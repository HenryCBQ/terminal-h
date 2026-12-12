import CoreGraphics

enum VTStroke: UInt8 {
    case none = 0
    case light = 1
    case heavy = 2
    case double = 3
}

struct VTBoxLines: Equatable {
    var up: VTStroke = .none
    var right: VTStroke = .none
    var down: VTStroke = .none
    var left: VTStroke = .none
}

enum VTBoxGlyph: Equatable {
    case lines(VTBoxLines)
    case arc(corner: VTArcCorner)
    case block(x: ClosedRange<Double>, y: ClosedRange<Double>)
    case shade(alpha: Double)
}

enum VTArcCorner: Equatable {
    case downRight
    case downLeft
    case upLeft
    case upRight
}

enum VTBoxDrawing {
    private static let linePatterns: [UInt32: String] = [
        0x2500: "0101", 0x2501: "0202", 0x2502: "1010", 0x2503: "2020",
        0x2504: "0101", 0x2505: "0202", 0x2506: "1010", 0x2507: "2020",
        0x2508: "0101", 0x2509: "0202", 0x250A: "1010", 0x250B: "2020",
        0x250C: "0110", 0x250D: "0210", 0x250E: "0120", 0x250F: "0220",
        0x2510: "0011", 0x2511: "0012", 0x2512: "0021", 0x2513: "0022",
        0x2514: "1100", 0x2515: "1200", 0x2516: "2100", 0x2517: "2200",
        0x2518: "1001", 0x2519: "1002", 0x251A: "2001", 0x251B: "2002",
        0x251C: "1110", 0x251D: "1210", 0x251E: "2110", 0x251F: "1120",
        0x2520: "2120", 0x2521: "2210", 0x2522: "1220", 0x2523: "2220",
        0x2524: "1011", 0x2525: "1012", 0x2526: "2011", 0x2527: "1021",
        0x2528: "2021", 0x2529: "2012", 0x252A: "1022", 0x252B: "2022",
        0x252C: "0111", 0x252D: "0112", 0x252E: "0211", 0x252F: "0212",
        0x2530: "0121", 0x2531: "0122", 0x2532: "0221", 0x2533: "0222",
        0x2534: "1101", 0x2535: "1102", 0x2536: "1201", 0x2537: "1202",
        0x2538: "2101", 0x2539: "2102", 0x253A: "2201", 0x253B: "2202",
        0x253C: "1111", 0x253D: "1112", 0x253E: "1211", 0x253F: "1212",
        0x2540: "2111", 0x2541: "1121", 0x2542: "2121", 0x2543: "2112",
        0x2544: "2211", 0x2545: "1122", 0x2546: "1221", 0x2547: "2212",
        0x2548: "1222", 0x2549: "2122", 0x254A: "2221", 0x254B: "2222",
        0x254C: "0101", 0x254D: "0202", 0x254E: "1010", 0x254F: "2020",
        0x2550: "0303", 0x2551: "3030", 0x2552: "0310", 0x2553: "0130",
        0x2554: "0330", 0x2555: "0013", 0x2556: "0031", 0x2557: "0033",
        0x2558: "1300", 0x2559: "3100", 0x255A: "3300", 0x255B: "1003",
        0x255C: "3001", 0x255D: "3003", 0x255E: "1310", 0x255F: "3130",
        0x2560: "3330", 0x2561: "1013", 0x2562: "3031", 0x2563: "3033",
        0x2564: "0313", 0x2565: "0131", 0x2566: "0333", 0x2567: "1303",
        0x2568: "3101", 0x2569: "3303", 0x256A: "1313", 0x256B: "3131",
        0x256C: "3333",
        0x2574: "0001", 0x2575: "1000", 0x2576: "0100", 0x2577: "0010",
        0x2578: "0002", 0x2579: "2000", 0x257A: "0200", 0x257B: "0020",
        0x257C: "0201", 0x257D: "1020", 0x257E: "0102", 0x257F: "2010",
    ]

    static func glyph(for text: String) -> VTBoxGlyph? {
        let scalars = text.unicodeScalars
        guard scalars.count == 1, let value = scalars.first?.value, (0x2500...0x259F).contains(value) else {
            return nil
        }
        if let pattern = linePatterns[value] { return .lines(lines(pattern)) }
        switch value {
        case 0x256D: return .arc(corner: .downRight)
        case 0x256E: return .arc(corner: .downLeft)
        case 0x256F: return .arc(corner: .upLeft)
        case 0x2570: return .arc(corner: .upRight)
        case 0x2580: return .block(x: 0...1, y: 0...0.5)
        case 0x2581...0x2588:
            let fraction = Double(value - 0x2580) / 8
            return .block(x: 0...1, y: (1 - fraction)...1)
        case 0x2589...0x258F:
            let fraction = Double(0x2590 - value) / 8
            return .block(x: 0...fraction, y: 0...1)
        case 0x2590: return .block(x: 0.5...1, y: 0...1)
        case 0x2591: return .shade(alpha: 0.25)
        case 0x2592: return .shade(alpha: 0.5)
        case 0x2593: return .shade(alpha: 0.75)
        case 0x2594: return .block(x: 0...1, y: 0...0.125)
        case 0x2595: return .block(x: 0.875...1, y: 0...1)
        default: return nil
        }
    }

    private static func lines(_ pattern: String) -> VTBoxLines {
        let strokes = pattern.compactMap { $0.wholeNumberValue.flatMap { VTStroke(rawValue: UInt8($0)) } }
        guard strokes.count == 4 else { return VTBoxLines() }
        return VTBoxLines(up: strokes[0], right: strokes[1], down: strokes[2], left: strokes[3])
    }

    static func draw(_ glyph: VTBoxGlyph, in rect: CGRect, light: CGFloat, color: CGColor, context: CGContext) {
        context.setFillColor(color)
        switch glyph {
        case .block(let x, let y):
            context.fill(
                CGRect(
                    x: rect.minX + rect.width * x.lowerBound, y: rect.minY + rect.height * y.lowerBound,
                    width: rect.width * (x.upperBound - x.lowerBound),
                    height: rect.height * (y.upperBound - y.lowerBound)))
        case .shade(let alpha):
            context.setFillColor(color.copy(alpha: color.alpha * alpha) ?? color)
            context.fill(rect)
        case .arc(let corner):
            drawArc(corner, in: rect, width: light, color: color, context: context)
        case .lines(let lines):
            drawLines(lines, in: rect, light: light, context: context)
        }
    }

    private static func thickness(_ stroke: VTStroke, light: CGFloat) -> CGFloat {
        stroke == .heavy ? light * 2 : light
    }

    private static func drawLines(_ lines: VTBoxLines, in rect: CGRect, light: CGFloat, context: CGContext) {
        let center = CGPoint(x: (rect.midX / light).rounded() * light, y: (rect.midY / light).rounded() * light)
        let gap = light * 2
        let vertical = max(thickness(lines.up, light: light), thickness(lines.down, light: light))
        let horizontal = max(thickness(lines.left, light: light), thickness(lines.right, light: light))

        func horizontalBar(from startX: CGFloat, to endX: CGFloat, stroke: VTStroke) {
            let width = thickness(stroke, light: light)
            let offsets: [CGFloat] = stroke == .double ? [-gap / 2 - width / 2, gap / 2 - width / 2] : [-width / 2]
            for offset in offsets {
                context.fill(
                    CGRect(x: min(startX, endX), y: center.y + offset, width: abs(endX - startX), height: width))
            }
        }

        func verticalBar(from startY: CGFloat, to endY: CGFloat, stroke: VTStroke) {
            let width = thickness(stroke, light: light)
            let offsets: [CGFloat] = stroke == .double ? [-gap / 2 - width / 2, gap / 2 - width / 2] : [-width / 2]
            for offset in offsets {
                context.fill(
                    CGRect(x: center.x + offset, y: min(startY, endY), width: width, height: abs(endY - startY)))
            }
        }

        let horizontalReach = lines.left == .double || lines.right == .double ? gap / 2 + horizontal : horizontal / 2
        let verticalReach = lines.up == .double || lines.down == .double ? gap / 2 + vertical : vertical / 2
        if lines.left != .none { horizontalBar(from: rect.minX, to: center.x + verticalReach, stroke: lines.left) }
        if lines.right != .none { horizontalBar(from: center.x - verticalReach, to: rect.maxX, stroke: lines.right) }
        if lines.up != .none { verticalBar(from: rect.minY, to: center.y + horizontalReach, stroke: lines.up) }
        if lines.down != .none { verticalBar(from: center.y - horizontalReach, to: rect.maxY, stroke: lines.down) }
    }

    private static func drawArc(
        _ corner: VTArcCorner, in rect: CGRect, width: CGFloat, color: CGColor, context: CGContext
    ) {
        let center = CGPoint(x: (rect.midX / width).rounded() * width, y: (rect.midY / width).rounded() * width)
        let radius = min(rect.width, rect.height) / 2
        let path = CGMutablePath()
        switch corner {
        case .downRight:
            path.move(to: CGPoint(x: center.x, y: rect.maxY))
            path.addArc(tangent1End: center, tangent2End: CGPoint(x: rect.maxX, y: center.y), radius: radius)
            path.addLine(to: CGPoint(x: rect.maxX, y: center.y))
        case .downLeft:
            path.move(to: CGPoint(x: center.x, y: rect.maxY))
            path.addArc(tangent1End: center, tangent2End: CGPoint(x: rect.minX, y: center.y), radius: radius)
            path.addLine(to: CGPoint(x: rect.minX, y: center.y))
        case .upLeft:
            path.move(to: CGPoint(x: center.x, y: rect.minY))
            path.addArc(tangent1End: center, tangent2End: CGPoint(x: rect.minX, y: center.y), radius: radius)
            path.addLine(to: CGPoint(x: rect.minX, y: center.y))
        case .upRight:
            path.move(to: CGPoint(x: center.x, y: rect.minY))
            path.addArc(tangent1End: center, tangent2End: CGPoint(x: rect.maxX, y: center.y), radius: radius)
            path.addLine(to: CGPoint(x: rect.maxX, y: center.y))
        }
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.butt)
        context.addPath(path)
        context.strokePath()
    }
}
