import AppKit
import DataFormats
import TerminalCore

public final class FileViewerController: NSViewController, ViewerHost {
    enum Layout {
        static let diskCheckDelay: TimeInterval = 0.15
    }

    public let url: URL
    public var onStateChange: (() -> Void)?
    public var onOpenLinkedFile: ((URL, String?) -> Void)?
    private var theme: ViewerTheme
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
    private var pendingReveal: Int?
    private var pendingAnchor: String?
    private var wantsFocus = false
    private var isMissing = false

    public init(url: URL, line: Int?, palette: ThemePalette, font: NSFont) {
        self.url = url
        theme = ViewerTheme(palette: palette, font: font)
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
            let data = try content.serializedData()
            try data.write(to: url)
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

    public func focus() {
        _ = view
        guard let window = view.window else {
            wantsFocus = true
            return
        }
        wantsFocus = false
        window.makeFirstResponder(content?.focusView ?? view)
    }

    public func apply(palette: ThemePalette) {
        guard palette != theme.palette else { return }
        theme = theme.with(palette: palette)
        applyTheme()
    }

    public func apply(font: NSFont) {
        guard font != theme.font else { return }
        theme = theme.with(font: font)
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
        guard let content else { return }
        if content is MessageViewer || content is LoadingViewer {
            load()
            return
        }
        let stamp = FileStamp.read(url)
        do {
            try content.reload(from: url)
            loadedStamp = stamp
            acknowledgedStamp = nil
            setBanner(nil, slot: .disk)
            contentStateDidChange()
        } catch {
            setBanner(
                BannerModel(
                    style: .danger, message: "\(ViewerCopy.reloadFailed): \(error.localizedDescription)", actions: []),
                slot: .disk)
        }
    }

    func saveRequested() {
        save()
    }

    func openLinkedFile(_ url: URL, anchor: String?) {
        onOpenLinkedFile?(url, anchor)
    }

    private func load() {
        loadGeneration += 1
        let generation = loadGeneration
        loadedStamp = FileStamp.read(url)
        guard let stamp = loadedStamp else {
            install(message(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.missingDetail, kind: "—"))
            return
        }
        let sample = FileLoadPlan.sample(of: url)
        let kind = ViewerKind.detect(fileName: url.lastPathComponent, sample: sample)
        let plan = FileLoadPlan.plan(fileSize: stamp.size, kind: kind)
        setBanner(
            plan.isTruncated
                ? BannerModel(style: .info, message: ViewerCopy.truncatedNotice(fileSize: stamp.size), actions: [])
                : nil,
            slot: .notice)
        switch kind {
        case .text, .json, .markdown:
            loadText(kind: kind, plan: plan)
        case .table(let delimiter):
            let url = url
            loadAsync(generation: generation) { try TableSource.csv(url: url, delimiter: delimiter, plan: plan) }
        case .spreadsheet:
            let url = url
            loadAsync(generation: generation) { try TableSource.spreadsheet(url: url) }
        case .image:
            if let viewer = ImageViewer(url: url, theme: theme) {
                install(viewer)
            } else if url.pathExtension.lowercased() == "svg" {
                loadText(kind: .text(.xml), plan: plan)
            } else {
                install(message(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.imageErrorDetail, kind: "Imagen"))
            }
        case .pdf:
            if let viewer = PDFViewer(url: url, theme: theme) {
                install(viewer)
            } else {
                install(message(title: ViewerCopy.unreadableTitle, detail: ViewerCopy.pdfErrorDetail, kind: "PDF"))
            }
        case .binary:
            install(
                message(
                    title: ViewerCopy.binaryTitle, detail: CountFormat.byteSize(stamp.size),
                    kind: ViewerCopy.binaryDescription(size: stamp.size), offersOpen: true))
        }
    }

    private func loadText(kind: ViewerKind, plan: FileLoadPlan) {
        do {
            let data = try FileLoadPlan.read(url, plan: plan)
            let decoded = TextFileCodec.decode(data)
            install(
                TextDocumentViewer(
                    kind: kind, decoded: decoded, isTruncated: plan.isTruncated, theme: theme, host: self,
                    documentURL: url))
        } catch {
            install(message(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—"))
        }
    }

    private func loadAsync(generation: Int, _ work: @escaping () throws -> TableSource) {
        install(LoadingViewer(theme: theme))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try work() }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                switch result {
                case .success(let source):
                    self.install(TableViewer(source: source, theme: self.theme, host: self))
                case .failure(let error as XLSXError):
                    self.install(
                        self.message(title: ViewerCopy.spreadsheetErrorTitle, detail: error.message, kind: "XLSX"))
                case .failure(let error):
                    self.install(
                        self.message(title: ViewerCopy.unreadableTitle, detail: error.localizedDescription, kind: "—"))
                }
            }
        }
    }

    private func message(title: String, detail: String, kind: String, offersOpen: Bool = true) -> MessageViewer {
        MessageViewer(
            url: url, title: title, detail: detail, kindDescription: kind, offersOpen: offersOpen, theme: theme)
    }

    private func install(_ newContent: ViewerContent) {
        let hadFocus = content?.focusView.map { view.window?.firstResponder === $0 } ?? false
        content = newContent
        ViewerControls.fill(contentContainer, with: newContent.view)
        header.setAccessories(newContent.accessoryViews)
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
        let current = FileStamp.read(url)
        let reaction = DiskChangePolicy.reaction(
            loaded: loadedStamp, current: current, acknowledged: acknowledgedStamp, hasLocalEdits: hasUnsavedChanges)
        switch reaction {
        case .ignore:
            break
        case .reload:
            isMissing = false
            reloadFromDisk()
        case .warn:
            isMissing = false
            let actions = [
                BannerAction(title: ViewerCopy.reload) { [weak self] in self?.reloadFromDisk() },
                BannerAction(title: ViewerCopy.keepMine) { [weak self] in
                    guard let self else { return }
                    self.acknowledgedStamp = FileStamp.read(self.url)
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
