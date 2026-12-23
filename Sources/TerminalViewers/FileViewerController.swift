import AppKit
import DataFormats
import TerminalCore

public final class FileViewerController: NSViewController, ViewerHost {
    enum Layout {
        static let diskCheckDelay: TimeInterval = 0.15
        static let reloadSpacing: TimeInterval = 0.5
        static let loadingIndicatorDelay: TimeInterval = 0.12
        static let pinchPerTextStep: CGFloat = 0.12
    }

    private enum PreparedContent {
        case missing
        case text(ViewerKind, DecodedText, FileLoadPlan, fileSize: Int64)
        case table(TableSource, FileLoadPlan, fileSize: Int64)
        case image(DecodedImage)
        case pdf
        case binary(size: Int64)
        case failure(title: String, detail: String, kind: String)
    }

    public let url: URL
    public var onStateChange: (() -> Void)?
    public var onOpenLinkedFile: ((_ url: URL, _ anchor: String?, _ inNewTab: Bool) -> Void)?
    private var theme: ViewerTheme
    private var baseFont: NSFont
    private let defaults: UserDefaults
    private var textZoom: CGFloat
    private var pinchRemainder: CGFloat = 0
    private let header: ViewerHeaderBar
    private let bannerStack = NSStackView()
    private var banners: [BannerSlot: ViewerBanner] = [:]
    private let contentContainer = NSView()
    private var content: ViewerContent?
    private var loadedStamp: FileStamp?
    private var acknowledgedStamp: FileStamp?
    private var watcher: FileWatcher?
    private var diskCheck: DispatchWorkItem?
    private var loadGeneration = 0
    private var diskGeneration = 0
    private var isLoading = false
    private var reloadInFlight = false
    private var reloadPending = false
    private var reloadPendingIsForced = false
    private let workQueue = DispatchQueue(label: "terminal-h.viewers.load", qos: .userInitiated)
    private var pendingReveal: Int?
    private var pendingAnchor: String?
    private var wantsFocus = false
    private var isMissing = false

    public init(url: URL, line: Int?, palette: ThemePalette, font: NSFont, defaults: UserDefaults = .standard) {
        self.url = url
        self.defaults = defaults
        baseFont = font
        textZoom = ViewerZoom.storedTextScale(in: defaults)
        theme = ViewerTheme(palette: palette, font: Self.scaled(font, by: textZoom))
        header = ViewerHeaderBar(theme: theme)
        pendingReveal = line
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        watcher?.cancel()
    }

    public var displayName: String { url.lastPathComponent }

    public var kindDescription: String { content?.kindDescription ?? ViewerCopy.loading }

    public var hasUnsavedChanges: Bool { content?.hasUnsavedChanges ?? false }

    public override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        bannerStack.orientation = .vertical
        bannerStack.spacing = 0
        bannerStack.alignment = .width
        for child in [header, bannerStack, contentContainer] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(child)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bannerStack.topAnchor.constraint(equalTo: header.bottomAnchor),
            bannerStack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bannerStack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: bannerStack.bottomAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        header.configure(url: url)
        header.zoomControl.onZoom = { [weak self] step in self?.zoom(step) }
        applyChrome()
        load()
        watcher = FileWatcher(url: url) { [weak self] in self?.fileDidChange() }
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        if wantsFocus { focus() }
    }

    @discardableResult
    public func save() -> Bool {
        _ = view
        guard let content else { return false }
        guard content.isEditable else { return !content.hasUnsavedChanges }
        let current = FileStamp.read(url)
        if !content.hasUnsavedChanges && current != nil { return true }
        if DiskChangePolicy.mustConfirmOverwrite(loaded: loadedStamp, current: current), !confirmOverwrite() {
            return false
        }
        do {
            guard let data = try serializedData(of: content) else { return false }
            diskGeneration += 1
            try AtomicFileWriter.write(data, to: url)
            content.didSave()
            loadedStamp = FileStamp.read(url)
            acknowledgedStamp = nil
            isMissing = false
            setBanner(nil, slot: .disk)
            contentStateDidChange()
            return true
        } catch {
            presentSaveError(error)
            return false
        }
    }

    private func serializedData(of content: ViewerContent) throws -> Data? {
        do {
            return try content.serializedData()
        } catch let error as UnrepresentableTextError {
            guard confirmUTF8(error) else { return nil }
            content.useUTF8Encoding()
            return try content.serializedData()
        }
    }

    public func reveal(line: Int?) {
        _ = view
        guard let line else { return }
        guard let content, !(content is LoadingViewer) else {
            pendingReveal = line
            return
        }
        content.reveal(line: line)
    }

    public func reveal(anchor: String) {
        _ = view
        guard let content, !(content is LoadingViewer) else {
            pendingAnchor = anchor
            return
        }
        content.reveal(anchor: anchor)
    }

    @discardableResult
    public func performFind(_ action: NSTextFinder.Action) -> Bool {
        guard let content, !(content is LoadingViewer) else { return false }
        return content.performFind(action)
    }

    public func focus() {
        _ = view
        guard let window = view.window else {
            wantsFocus = true
            return
        }
        wantsFocus = content == nil || content is LoadingViewer
        window.makeFirstResponder(content?.focusView ?? view)
    }

    public func apply(palette: ThemePalette) {
        guard palette != theme.palette else { return }
        theme = theme.with(palette: palette)
        applyTheme()
    }

    public func apply(font: NSFont) {
        guard font != baseFont else { return }
        baseFont = font
        refreshFont()
    }

    @discardableResult
    public func zoom(_ step: ViewerZoomStep) -> Bool {
        _ = view
        guard let content else { return true }
        switch content.zoomMode {
        case .none:
            return content is LoadingViewer
        case .fitted:
            content.zoom(step)
        case .text:
            let scale = ViewerZoom.textScale(after: step, from: textZoom)
            guard scale != textZoom else { return true }
            textZoom = scale
            defaults.set(Double(scale), forKey: ViewerZoom.textDefaultsKey)
            refreshFont()
        }
        zoomDidChange()
        return true
    }

    public override func magnify(with event: NSEvent) {
        guard content?.zoomMode == .text else { return super.magnify(with: event) }
        if event.phase == .began { pinchRemainder = 0 }
        pinchRemainder += event.magnification
        guard abs(pinchRemainder) >= Layout.pinchPerTextStep else { return }
        zoom(pinchRemainder > 0 ? .zoomIn : .zoomOut)
        pinchRemainder = 0
    }

    func zoomDidChange() {
        guard let content else { return }
        header.zoomControl.update(
            mode: content.zoomMode, scale: content.zoomMode == .text ? textZoom : content.zoomScale)
    }

    private static func scaled(_ font: NSFont, by scale: CGFloat) -> NSFont {
        guard scale != 1 else { return font }
        return NSFont(descriptor: font.fontDescriptor, size: (font.pointSize * scale * 2).rounded() / 2) ?? font
    }

    private func refreshFont() {
        theme = theme.with(font: Self.scaled(baseFont, by: textZoom))
        applyTheme()
    }

    func contentStateDidChange() {
        header.setDirty(hasUnsavedChanges)
        header.setDetail(kindDescription)
        onStateChange?()
    }

    func setBanner(_ model: BannerModel?, slot: BannerSlot) {
        banners[slot]?.removeFromSuperview()
        banners[slot] = nil
        if let model {
            banners[slot] = ViewerBanner(model: model, theme: theme)
        }
        bannerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for slot in BannerSlot.allCases {
            if let banner = banners[slot] { bannerStack.addArrangedSubview(banner) }
        }
    }

    func reloadFromDisk() {
        reloadFromDisk(force: true)
    }

    private func reloadFromDisk(force: Bool, knownStamp: FileStamp? = nil) {
        if isLoading || reloadInFlight {
            reloadPending = true
            reloadPendingIsForced = reloadPendingIsForced || force
            return
        }
        guard let content, !(content is MessageViewer), !(content is LoadingViewer) else {
            load()
            return
        }
        reloadInFlight = true
        let generation = diskGeneration
        let task = content.reloadTask(from: url)
        let url = url
        workQueue.async { [weak self] in
            let stamp = knownStamp ?? FileStamp.read(url)
            let result = Result { try task() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.reloadInFlight = false
                self.finishReload(result, stamp: stamp, content: content, generation: generation, force: force)
                self.drainPendingReload()
            }
        }
    }

    private func finishReload(
        _ result: Result<() -> Void, Error>, stamp: FileStamp?, content: ViewerContent, generation: Int, force: Bool
    ) {
        guard diskGeneration == generation, self.content === content else { return }
        if !force && content.hasUnsavedChanges {
            react(to: FileStamp.read(url))
            return
        }
        switch result {
        case .success(let apply):
            apply()
            loadedStamp = stamp
            acknowledgedStamp = nil
            setBanner(nil, slot: .disk)
            contentStateDidChange()
        case .failure(let error):
            setBanner(
                BannerModel(
                    style: .danger, message: "\(ViewerCopy.reloadFailed): \(error.localizedDescription)", actions: []),
                slot: .disk)
        }
    }

    private func drainPendingReload() {
        guard reloadPending else { return }
        let forced = reloadPendingIsForced
        reloadPending = false
        reloadPendingIsForced = false
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.reloadSpacing) { [weak self] in
            if forced {
                self?.reloadFromDisk(force: true)
            } else {
                self?.evaluateDiskChange()
            }
        }
    }

    func saveRequested() {
        save()
    }

    func openLinkedFile(_ url: URL, anchor: String?, inNewTab: Bool) {
        onOpenLinkedFile?(url, anchor, inNewTab)
    }

    private func load() {
        loadGeneration += 1
        diskGeneration += 1
        isLoading = true
        let generation = loadGeneration
        let url = url
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.loadingIndicatorDelay) { [weak self] in
            guard let self, self.isLoading, self.loadGeneration == generation, !(self.content is LoadingViewer)
            else { return }
            self.install(LoadingViewer(theme: self.theme))
        }
        workQueue.async { [weak self] in
            let stamp = FileStamp.read(url)
            let prepared = Self.prepare(url, stamp: stamp)
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                self.isLoading = false
                self.loadedStamp = stamp
                self.present(prepared)
                self.drainPendingReload()
            }
        }
    }

    private static func prepare(_ url: URL, stamp: FileStamp?) -> PreparedContent {
        guard let stamp else { return .missing }
        let kind = ViewerKind.detect(fileName: url.lastPathComponent, sample: FileLoadPlan.sample(of: url))
        let plan = FileLoadPlan.plan(fileSize: stamp.size, kind: kind)
        switch kind {
        case .text, .json, .markdown:
            return prepareText(url, kind: kind, plan: plan, fileSize: stamp.size)
        case .table(let delimiter):
            do {
                return .table(
                    try TableSource.csv(url: url, delimiter: delimiter, plan: plan), plan, fileSize: stamp.size)
            } catch {
                return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
            }
        case .spreadsheet:
            do {
                return .table(try TableSource.spreadsheet(url: url), plan, fileSize: stamp.size)
            } catch let error as XLSXError {
                return .failure(title: ViewerCopy.spreadsheetErrorTitle, detail: error.message, kind: "XLSX")
            } catch {
                return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
            }
        case .image:
            if let decoded = ImageViewer.decode(url) { return .image(decoded) }
            if url.pathExtension.lowercased() == "svg" {
                return prepareText(url, kind: .text(.xml), plan: plan, fileSize: stamp.size)
            }
            return .failure(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.imageErrorDetail, kind: "Imagen")
        case .pdf:
            return .pdf
        case .binary:
            return .binary(size: stamp.size)
        }
    }

    private static func prepareText(_ url: URL, kind: ViewerKind, plan: FileLoadPlan, fileSize: Int64)
        -> PreparedContent
    {
        do {
            let decoded = TextFileCodec.decode(try FileLoadPlan.read(url, plan: plan))
            return .text(kind, decoded, plan, fileSize: fileSize)
        } catch {
            return .failure(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—")
        }
    }

    private func present(_ prepared: PreparedContent) {
        var truncated: (size: Int64, shown: Int)?
        switch prepared {
        case .text(_, _, let plan, let fileSize), .table(_, let plan, let fileSize):
            truncated = plan.isTruncated ? (fileSize, plan.readLength ?? FileLoadPlan.truncatedLength) : nil
        default:
            truncated = nil
        }
        setBanner(
            truncated.map {
                BannerModel(
                    style: .info, message: ViewerCopy.truncatedNotice(fileSize: $0.size, shown: $0.shown), actions: [])
            },
            slot: .notice)
        switch prepared {
        case .missing:
            install(message(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.missingDetail, kind: "—"))
        case .text(let kind, let decoded, let plan, _):
            install(
                TextDocumentViewer(
                    kind: kind, decoded: decoded, isTruncated: plan.isTruncated, theme: theme, host: self,
                    documentURL: url))
        case .table(let source, _, _):
            install(TableViewer(source: source, theme: theme, host: self))
        case .image(let decoded):
            install(ImageViewer(decoded: decoded, theme: theme, host: self))
        case .pdf:
            if let viewer = PDFViewer(url: url, theme: theme, host: self) {
                install(viewer)
            } else {
                install(message(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.pdfErrorDetail, kind: "PDF"))
            }
        case .binary(let size):
            install(
                message(
                    title: ViewerCopy.binaryTitle, detail: CountFormat.byteSize(size),
                    kind: ViewerCopy.binaryDescription(size: size)))
        case .failure(let title, let detail, let kind):
            install(message(title: title, detail: detail, kind: kind))
        }
    }

    private func message(title: String, detail: String, kind: String) -> MessageViewer {
        MessageViewer(
            url: url, title: title, detail: detail, kindDescription: kind, theme: theme)
    }

    private func install(_ newContent: ViewerContent) {
        let hadFocus = content?.focusView.map { view.window?.firstResponder === $0 } ?? false
        content = newContent
        ViewerControls.fill(contentContainer, with: newContent.view)
        header.setAccessories(newContent.accessoryViews)
        zoomDidChange()
        contentStateDidChange()
        guard !(newContent is LoadingViewer) else { return }
        if let line = pendingReveal {
            pendingReveal = nil
            DispatchQueue.main.async { [weak newContent] in newContent?.reveal(line: line) }
        }
        if let anchor = pendingAnchor {
            pendingAnchor = nil
            DispatchQueue.main.async { [weak newContent] in newContent?.reveal(anchor: anchor) }
        }
        if hadFocus || wantsFocus {
            DispatchQueue.main.async { [weak self] in self?.focus() }
        }
    }

    private func fileDidChange() {
        diskCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluateDiskChange() }
        diskCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.diskCheckDelay, execute: work)
    }

    private func evaluateDiskChange() {
        let url = url
        workQueue.async { [weak self] in
            let current = FileStamp.read(url)
            DispatchQueue.main.async { self?.react(to: current) }
        }
    }

    private func react(to current: FileStamp?) {
        let reaction = DiskChangePolicy.reaction(
            loaded: loadedStamp, current: current, acknowledged: acknowledgedStamp, hasLocalEdits: hasUnsavedChanges)
        switch reaction {
        case .ignore:
            break
        case .reload:
            isMissing = false
            reloadFromDisk(force: false, knownStamp: current)
        case .warn:
            isMissing = false
            let actions = [
                BannerAction(title: ViewerCopy.reload) { [weak self] in self?.reloadFromDisk() },
                BannerAction(title: ViewerCopy.keepMine) { [weak self] in
                    guard let self else { return }
                    self.acknowledgedStamp = current
                    self.setBanner(nil, slot: .disk)
                },
            ]
            setBanner(BannerModel(style: .warning, message: ViewerCopy.diskChanged, actions: actions), slot: .disk)
        case .deleted:
            guard !isMissing else { return }
            isMissing = true
            let dismiss = BannerAction(title: ViewerCopy.dismiss) { [weak self] in self?.setBanner(nil, slot: .disk) }
            setBanner(BannerModel(style: .warning, message: ViewerCopy.diskDeleted, actions: [dismiss]), slot: .disk)
        }
    }

    private func confirmOverwrite() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ViewerCopy.overwriteTitle
        alert.informativeText = ViewerCopy.overwriteMessage
        alert.addButton(withTitle: ViewerCopy.overwrite)
        alert.addButton(withTitle: ViewerCopy.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func confirmUTF8(_ error: UnrepresentableTextError) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ViewerCopy.encodingTitle
        alert.informativeText = error.errorDescription ?? ""
        alert.addButton(withTitle: ViewerCopy.saveAsUTF8)
        alert.addButton(withTitle: ViewerCopy.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func presentSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = ViewerCopy.saveFailedTitle
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: ViewerCopy.ok)
        if let window = view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func applyChrome() {
        view.appearance = theme.appearance
        view.layer?.backgroundColor = theme.background.cgColor
        header.apply(theme: theme)
        banners.values.forEach { $0.apply(theme: theme) }
    }

    private func applyTheme() {
        guard isViewLoaded else { return }
        applyChrome()
        content?.apply(theme: theme)
    }
}
