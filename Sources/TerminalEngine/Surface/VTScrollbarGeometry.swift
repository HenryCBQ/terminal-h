import CoreGraphics

struct VTScrollbarGeometry: Equatable {
    static let inset: CGFloat = 4
    static let minimumThumbHeight: CGFloat = 24
    static let hitWidth: CGFloat = 14

    let height: CGFloat
    let scrollbar: VTScrollbar

    var isScrollable: Bool { scrollbar.total > scrollbar.length && scrollbar.length > 0 && height > 2 * Self.inset }

    var trackHeight: CGFloat { max(height - 2 * Self.inset, 0) }

    var thumbHeight: CGFloat {
        guard isScrollable else { return trackHeight }
        return min(
            max(trackHeight * CGFloat(scrollbar.length) / CGFloat(scrollbar.total), Self.minimumThumbHeight),
            trackHeight)
    }

    var maximumOffset: Int { max(scrollbar.total - scrollbar.length, 0) }

    var thumbTop: CGFloat {
        guard isScrollable, maximumOffset > 0 else { return Self.inset }
        let progress = min(max(CGFloat(scrollbar.offset) / CGFloat(maximumOffset), 0), 1)
        return Self.inset + (trackHeight - thumbHeight) * progress
    }

    func thumbContains(y: CGFloat) -> Bool { y >= thumbTop && y <= thumbTop + thumbHeight }

    func offset(forThumbTop top: CGFloat) -> Int {
        let travel = trackHeight - thumbHeight
        guard isScrollable, travel > 0 else { return 0 }
        let progress = min(max((top - Self.inset) / travel, 0), 1)
        return Int((progress * CGFloat(maximumOffset)).rounded())
    }

    func offset(centeringThumbAt y: CGFloat) -> Int { offset(forThumbTop: y - thumbHeight / 2) }
}
