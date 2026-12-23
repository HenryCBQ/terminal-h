import AppKit

final class ImageViewer: NSObject, ViewerContent {
    enum Layout {
        static let minimumMagnification: CGFloat = 0.02
        static let maximumMagnification: CGFloat = 32
        static let fitMargin: CGFloat = 24
    }

    let view: NSView
    private let scrollView = FocusableScrollView()
    private let board = CheckerboardView()
    private let imageView = NSImageView()
    private var pixelSize: NSSize
    private var userZoomed = false
    private var frameObserver: NSObjectProtocol?

    private weak var host: ViewerHost?

    init(decoded: DecodedImage, theme: ViewerTheme, host: ViewerHost) {
        self.host = host
        pixelSize = decoded.pixelSize
        let image = decoded.image
        view = scrollView
        super.init()
        scrollView.contentView = CenteringClipView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Layout.minimumMagnification
        scrollView.maxMagnification = Layout.maximumMagnification
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.animates = true
        imageView.autoresizingMask = [.width, .height]
        board.addSubview(imageView)
        scrollView.documentView = board
        show(image, keepingZoom: false)
        apply(theme: theme)
        scrollView.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scrollView, queue: .main
        ) { [weak self] _ in
            self?.fitIfNeeded()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(userDidMagnify), name: NSScrollView.didEndLiveMagnifyNotification,
            object: scrollView)
    }

    deinit {
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
        NotificationCenter.default.removeObserver(self)
    }

    var kindDescription: String {
        ViewerCopy.imageDescription(width: Int(pixelSize.width), height: Int(pixelSize.height))
    }

    var focusView: NSView? { scrollView }

    var zoomMode: ViewerZoomMode { .fitted }

    var zoomScale: CGFloat { scrollView.magnification }

    func zoom(_ step: ViewerZoomStep) {
        guard let scale = ViewerZoom.fittedScale(after: step, from: scrollView.magnification) else {
            userZoomed = false
            fitIfNeeded()
            return
        }
        setMagnification(scale)
        userZoomed = true
    }

    private func setMagnification(_ value: CGFloat) {
        let clamped = min(max(value, Layout.minimumMagnification), Layout.maximumMagnification)
        let visible = scrollView.documentVisibleRect
        scrollView.setMagnification(clamped, centeredAt: NSPoint(x: visible.midX, y: visible.midY))
        host?.zoomDidChange()
    }

    func reloadTask(from url: URL) -> ViewerReload {
        { [weak self] in
            guard let decoded = Self.decode(url) else { throw ViewerError(message: ViewerCopy.imageErrorDetail) }
            return {
                guard let self else { return }
                let sameSize = decoded.pixelSize == self.pixelSize
                self.pixelSize = decoded.pixelSize
                self.show(decoded.image, keepingZoom: sameSize)
            }
        }
    }

    static func decode(_ url: URL) -> DecodedImage? {
        if let decoded = ImageDecoder.decode(url, maximumPixelSize: ImageDecoder.viewerMaximumPixelSize) {
            return decoded
        }
        guard let image = NSImage(contentsOf: url), image.isValid else { return nil }
        return DecodedImage(image: image, pixelSize: pixelSize(of: image))
    }

    func apply(theme: ViewerTheme) {
        scrollView.backgroundColor = theme.chrome
        board.light = theme.palette.isLight ? .white : NSColor(white: 0.22, alpha: 1)
        board.dark = theme.palette.isLight ? NSColor(white: 0.9, alpha: 1) : NSColor(white: 0.17, alpha: 1)
        board.needsDisplay = true
    }

    private func show(_ image: NSImage, keepingZoom: Bool) {
        let size = image.size.width > 0 && image.size.height > 0 ? image.size : pixelSize
        imageView.image = image
        board.frame = NSRect(origin: .zero, size: size)
        imageView.frame = board.bounds
        if !keepingZoom { userZoomed = false }
        fitIfNeeded()
    }

    @objc private func userDidMagnify() {
        userZoomed = true
        host?.zoomDidChange()
    }

    private func fitIfNeeded() {
        guard !userZoomed else { return }
        let available = scrollView.contentSize
        let size = board.frame.size
        guard size.width > 0, size.height > 0, available.width > 0, available.height > 0 else { return }
        let fit = min(
            (available.width - Layout.fitMargin) / size.width, (available.height - Layout.fitMargin) / size.height)
        scrollView.magnification = max(Layout.minimumMagnification, min(1, fit))
        host?.zoomDidChange()
    }

    static func pixelSize(of image: NSImage) -> NSSize {
        let widest = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        if let widest, widest.pixelsWide > 0, widest.pixelsHigh > 0 {
            return NSSize(width: widest.pixelsWide, height: widest.pixelsHigh)
        }
        return image.size
    }
}
