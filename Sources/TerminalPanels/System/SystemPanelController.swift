import AppKit
import SystemProbe
import TerminalCore

final class SystemPanelController: NSViewController, SidebarPanel {
    private enum Layout {
        static let historyLength = 60
        static var sparklineHeight: CGFloat { PanelStyle.scaled(44) }
        static var networkSparklineHeight: CGFloat { PanelStyle.scaled(36) }
        static var coreBarsHeight: CGFloat { PanelStyle.scaled(28) }
        static var meterHeight: CGFloat { PanelStyle.scaled(7) }
        static var diskMeterHeight: CGFloat { PanelStyle.scaled(6) }
        static var cardSpacing: CGFloat { PanelStyle.scaled(10) }
        static var captionGap: CGFloat { PanelStyle.scaled(2) }
        static let interval: TimeInterval = 1
        static let quickSecondSample: TimeInterval = 0.5
        static let tolerance: TimeInterval = 0.2
        static let minimumNetworkScale: Double = 16_000
        static let trackAlpha: CGFloat = 0.6
        static let cachedAlpha: CGFloat = 0.45
        static let compressedColorIndex = 5
        static let gpuColorIndex = 5
    }

    private enum Copy {
        static let cpu = "CPU"
        static let gpu = "GPU"
        static let thisMac = "Este Mac"
        static let inUse = "en uso"
        static let history = "Últimos 60 segundos"
        static let gpuMemory = "Memoria en uso"
        static let gpuMemoryHelp = "Memoria del sistema que la GPU tiene en uso ahora"
        static let model = "Modelo"
        static let chip = "Chip"
        static let installedMemory = "Memoria"
        static let macOS = "macOS"
        static let poweredOn = "Encendido"
        static let build = "Compilación"
        static let hostName = "Nombre del equipo"
        static let memory = "Memoria"
        static let disk = "Disco"
        static let network = "Red"
        static let battery = "Batería"
        static let apps = "Apps"
        static let wired = "Permanente"
        static let compressed = "Comprimida"
        static let cached = "En caché"
        static let swap = "Intercambio"
        static let pressure = "Presión"
        static let received = "Recibido"
        static let sent = "Enviado"
        static let noData = "—"
    }

    private var palette: ThemePalette
    private let sampler = SystemSampler()
    private let samplingQueue = DispatchQueue(label: "terminal-h.sidebar.system", qos: .utility)
    private var timer: Timer?
    private var isSampling = false
    private var isActive = false
    private var cpuHistory = SampleHistory(capacity: Layout.historyLength)
    private var gpuHistory = SampleHistory(capacity: Layout.historyLength)
    private var receivedHistory = SampleHistory(capacity: Layout.historyLength)
    private var sentHistory = SampleHistory(capacity: Layout.historyLength)
    private var latest = SystemSnapshot()

    private let cpuCard = SystemCardView(title: Copy.cpu)
    private let cpuHero = HeroValueView(detail: Copy.inUse)
    private let cpuSparkline = SparklineView()
    private let coreBars = CoreBarsView()
    private let cpuCaption = PanelStyle.label(font: PanelStyle.font(PanelStyle.secondaryFontSize + 0.5))

    private let gpuCard = SystemCardView(title: Copy.gpu)
    private let gpuHero = HeroValueView(detail: Copy.inUse)
    private let gpuSparkline = SparklineView()
    private let gpuMemoryRow = LegendRow(name: Copy.gpuMemory, showsDot: false)

    private let memoryCard = SystemCardView(title: Copy.memory)
    private let memoryMeter = MeterBarView()
    private let appRow = LegendRow(name: Copy.apps)
    private let wiredRow = LegendRow(name: Copy.wired)
    private let compressedRow = LegendRow(name: Copy.compressed)
    private let cachedRow = LegendRow(name: Copy.cached)
    private let swapRow = LegendRow(name: Copy.swap, showsDot: false)
    private let pressureRow = LegendRow(name: Copy.pressure, showsDot: false)

    private let diskCard = SystemCardView(title: Copy.disk)
    private var diskRows: [(name: String, label: LegendRow, meter: MeterBarView)] = []

    private let networkCard = SystemCardView(title: Copy.network)
    private let receivedRow = LegendRow(name: Copy.received)
    private let sentRow = LegendRow(name: Copy.sent)
    private let networkSparkline = SparklineView()

    private let batteryCard = SystemCardView(title: Copy.battery)
    private let batteryMeter = MeterBarView()
    private let batteryLabel = PanelStyle.label(font: PanelStyle.font(PanelStyle.secondaryFontSize + 0.5))

    private let macCard = SystemCardView(title: Copy.thisMac)
    private let modelRow = LegendRow(name: Copy.model, showsDot: false)
    private let chipRow = LegendRow(name: Copy.chip, showsDot: false)
    private let installedMemoryRow = LegendRow(name: Copy.installedMemory, showsDot: false)
    private let versionRow = LegendRow(name: Copy.macOS, showsDot: false)
    private let uptimeRow = LegendRow(name: Copy.poweredOn, showsDot: false)

    private var macRows: [LegendRow] { [modelRow, chipRow, installedMemoryRow, versionRow, uptimeRow] }

    init(palette: ThemePalette) {
        self.palette = palette
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        [cpuSparkline, gpuSparkline, networkSparkline].forEach {
            $0.capacity = Layout.historyLength
            $0.toolTip = Copy.history
        }
        cpuCaption.setContentHuggingPriority(.init(1), for: .horizontal)
        cpuCard.body.addArrangedSubview(cpuHero)
        cpuCard.body.addArrangedSubview(SystemCardView.fixedHeight(cpuSparkline, Layout.sparklineHeight))
        cpuCard.body.addArrangedSubview(cpuCaption)
        cpuCard.body.setCustomSpacing(Layout.captionGap, after: cpuCaption)
        cpuCard.body.addArrangedSubview(SystemCardView.fixedHeight(coreBars, Layout.coreBarsHeight))
        gpuCard.valueIsMuted = true
        gpuCard.isHidden = true
        gpuMemoryRow.toolTip = Copy.gpuMemoryHelp
        gpuCard.body.addArrangedSubview(gpuHero)
        gpuCard.body.addArrangedSubview(SystemCardView.fixedHeight(gpuSparkline, Layout.sparklineHeight))
        gpuCard.body.addArrangedSubview(gpuMemoryRow)
        memoryCard.body.addArrangedSubview(SystemCardView.fixedHeight(memoryMeter, Layout.meterHeight))
        [appRow, wiredRow, compressedRow, cachedRow, swapRow, pressureRow].forEach(
            memoryCard.body.addArrangedSubview)
        [receivedRow, sentRow].forEach(networkCard.body.addArrangedSubview)
        networkCard.body.addArrangedSubview(
            SystemCardView.fixedHeight(networkSparkline, Layout.networkSparklineHeight))
        batteryCard.body.addArrangedSubview(SystemCardView.fixedHeight(batteryMeter, Layout.meterHeight))
        batteryCard.body.addArrangedSubview(batteryLabel)
        batteryCard.isHidden = true
        macRows.forEach(macCard.body.addArrangedSubview)
        macCard.isHidden = true

        let stack = NSStackView(views: [
            cpuCard, gpuCard, memoryCard, diskCard, networkCard, batteryCard, macCard,
        ])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = Layout.cardSpacing
        stack.edgeInsets = NSEdgeInsets(
            top: Layout.cardSpacing, left: PanelStyle.inset, bottom: PanelStyle.inset, right: PanelStyle.inset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for arranged in stack.arrangedSubviews {
            arranged.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * PanelStyle.inset).isActive = true
        }
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let scroll = PanelStyle.scrollView(for: document)
        let root = NSView()
        root.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        view = root
        apply(palette: palette)
    }

    func update(_ context: SidebarContext) {}

    func apply(palette: ThemePalette) {
        self.palette = palette
        guard isViewLoaded else { return }
        [cpuCard, gpuCard, memoryCard, diskCard, networkCard, batteryCard, macCard].forEach {
            $0.apply(palette: palette)
        }
        [cpuHero, gpuHero].forEach { $0.apply(palette: palette) }
        let track = NSColor(panel: palette.divider)
        [cpuSparkline, gpuSparkline, networkSparkline].forEach { $0.baselineColor = track }
        coreBars.trackColor = track.withAlphaComponent(Layout.trackAlpha)
        coreBars.barColor = NSColor(panel: palette.accent)
        memoryMeter.trackColor = track
        batteryMeter.trackColor = track
        cpuCaption.textColor = NSColor(panel: palette.muted)
        batteryLabel.textColor = NSColor(panel: palette.muted)
        appRow.apply(palette: palette, dotColor: memoryColors.app)
        wiredRow.apply(palette: palette, dotColor: memoryColors.wired)
        compressedRow.apply(palette: palette, dotColor: memoryColors.compressed)
        cachedRow.apply(palette: palette, dotColor: memoryColors.cached)
        swapRow.apply(palette: palette, dotColor: nil)
        pressureRow.apply(palette: palette, dotColor: nil)
        receivedRow.apply(palette: palette, dotColor: NSColor(panel: palette.accent))
        sentRow.apply(palette: palette, dotColor: NSColor(panel: palette.success))
        for row in diskRows {
            row.label.apply(palette: palette, dotColor: nil)
            row.meter.trackColor = track
        }
        gpuMemoryRow.apply(palette: palette, dotColor: nil)
        macRows.forEach { $0.apply(palette: palette, dotColor: nil) }
        render(latest)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        timer?.invalidate()
        timer = nil
        guard active else { return }
        let timer = Timer(timeInterval: Layout.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestSample() }
        }
        timer.tolerance = Layout.tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        requestSample()
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.quickSecondSample) { [weak self] in
            self?.requestSample()
        }
    }

    private func requestSample() {
        guard isActive, !isSampling else { return }
        isSampling = true
        let sampler = sampler
        samplingQueue.async { [weak self] in
            let snapshot = sampler.sample()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isSampling = false
                guard self.isActive else { return }
                self.receive(snapshot)
            }
        }
    }

    private func receive(_ snapshot: SystemSnapshot) {
        if let cpu = snapshot.cpu { cpuHistory.append(cpu.total) }
        if let gpu = snapshot.gpu { gpuHistory.append(gpu.utilization) }
        if let network = snapshot.network {
            receivedHistory.append(network.receivedPerSecond)
            sentHistory.append(network.sentPerSecond)
        }
        var merged = snapshot
        if !snapshot.includesSlowProbes {
            merged.disks = latest.disks
            merged.battery = latest.battery
            merged.summary = latest.summary
        }
        latest = merged
        render(merged)
    }

    private var memoryColors: (app: NSColor, wired: NSColor, compressed: NSColor, cached: NSColor) {
        let compressed =
            palette.ansi.indices.contains(Layout.compressedColorIndex)
            ? palette.ansi[Layout.compressedColorIndex] : palette.danger
        return (
            NSColor(panel: palette.accent), NSColor(panel: palette.warning), NSColor(panel: compressed),
            NSColor(panel: palette.muted, alpha: Layout.cachedAlpha)
        )
    }

    private func render(_ snapshot: SystemSnapshot) {
        renderCPU(snapshot.cpu, summary: snapshot.summary)
        renderGPU(snapshot.gpu)
        renderMemory(snapshot.memory)
        renderDisks(snapshot.disks)
        renderNetwork(snapshot.network)
        renderBattery(snapshot.battery)
        renderMac(snapshot.summary, memory: snapshot.memory)
    }

    private func renderCPU(_ cpu: CPUUsage?, summary: SystemSummary?) {
        cpuHero.valueLabel.stringValue = cpu.map { SystemFormat.percent($0.total) } ?? Copy.noData
        cpuSparkline.series = [.init(values: cpuHistory.values, color: NSColor(panel: palette.accent))]
        cpuSparkline.maximum = 1
        let values = cpu?.perCore ?? []
        let kinds = summary?.coreKinds.count == values.count ? summary?.coreKinds ?? [] : []
        coreBars.values = values
        coreBars.groupStarts = CoreGroups.groupStarts(kinds)
        cpuCaption.toolTip = summary?.chipName
        cpuCaption.stringValue =
            cpu == nil
            ? ""
            : SystemFormat.coreCaption(
                total: values.count, kinds: kinds, performance: summary?.performanceCoreCount,
                efficiency: summary?.efficiencyCoreCount)
    }

    private func renderGPU(_ gpu: GPUStatus?) {
        gpuCard.isHidden = gpu == nil
        guard let gpu else { return }
        gpuCard.valueLabel.stringValue = SystemFormat.gpuSubtitle(name: gpu.name, cores: gpu.coreCount)
        gpuHero.valueLabel.stringValue = SystemFormat.percent(gpu.utilization)
        let color =
            palette.ansi.indices.contains(Layout.gpuColorIndex) ? palette.ansi[Layout.gpuColorIndex] : palette.accent
        gpuSparkline.series = [.init(values: gpuHistory.values, color: NSColor(panel: color))]
        gpuSparkline.maximum = 1
        gpuMemoryRow.isHidden = gpu.memoryInUse == nil
        gpuMemoryRow.valueLabel.stringValue = gpu.memoryInUse.map(SystemFormat.memory) ?? Copy.noData
    }

    private func renderMemory(_ memory: MemoryStatus?) {
        guard let memory, memory.total > 0 else {
            memoryCard.valueLabel.stringValue = Copy.noData
            return
        }
        memoryCard.valueLabel.stringValue = SystemFormat.usage(used: memory.used, total: memory.total)
        let total = Double(memory.total)
        let colors = memoryColors
        memoryMeter.segments = [
            .init(fraction: Double(memory.app) / total, color: colors.app),
            .init(fraction: Double(memory.wired) / total, color: colors.wired),
            .init(fraction: Double(memory.compressed) / total, color: colors.compressed),
            .init(fraction: Double(memory.cached) / total, color: colors.cached),
        ]
        appRow.valueLabel.stringValue = SystemFormat.memory(memory.app)
        wiredRow.valueLabel.stringValue = SystemFormat.memory(memory.wired)
        compressedRow.valueLabel.stringValue = SystemFormat.memory(memory.compressed)
        cachedRow.valueLabel.stringValue = SystemFormat.memory(memory.cached)
        swapRow.valueLabel.stringValue = SystemFormat.memory(memory.swapUsed)
        pressureRow.valueLabel.stringValue = SystemFormat.pressure(memory.pressure)
        let pressureColor =
            switch memory.pressure {
            case .normal: palette.success
            case .warning: palette.warning
            case .critical: palette.danger
            }
        pressureRow.valueLabel.textColor = NSColor(panel: pressureColor)
    }

    private func renderDisks(_ disks: [DiskStatus]?) {
        guard let disks else { return }
        diskCard.isHidden = disks.isEmpty
        if diskRows.map(\.name) != disks.map(\.mountPath) { rebuildDiskRows(disks) }
        for (row, disk) in zip(diskRows, disks) {
            row.label.nameLabel.stringValue = disk.name
            row.label.valueLabel.stringValue = SystemFormat.free(disk.available)
            row.label.toolTip = SystemFormat.freeSpace(available: disk.available, total: disk.total)
            let used = disk.total > 0 ? Double(disk.total - min(disk.available, disk.total)) / Double(disk.total) : 0
            let color = used > 0.9 ? palette.danger : used > 0.75 ? palette.warning : palette.accent
            row.meter.segments = [.init(fraction: used, color: NSColor(panel: color))]
        }
    }

    private func rebuildDiskRows(_ disks: [DiskStatus]) {
        diskCard.body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        diskRows = disks.map { disk in
            let label = LegendRow(name: disk.name, showsDot: false)
            label.valueLabel.font = PanelStyle.digits(PanelStyle.secondaryFontSize)
            label.apply(palette: palette, dotColor: nil)
            let meter = MeterBarView()
            meter.trackColor = NSColor(panel: palette.divider)
            diskCard.body.addArrangedSubview(label)
            diskCard.body.addArrangedSubview(SystemCardView.fixedHeight(meter, Layout.diskMeterHeight))
            return (disk.mountPath, label, meter)
        }
    }

    private func renderNetwork(_ network: NetworkRates?) {
        receivedRow.valueLabel.stringValue = network.map { "↓ " + ByteFormat.rate($0.receivedPerSecond) } ?? Copy.noData
        sentRow.valueLabel.stringValue = network.map { "↑ " + ByteFormat.rate($0.sentPerSecond) } ?? Copy.noData
        networkSparkline.maximum = max(
            receivedHistory.maximum, sentHistory.maximum, Layout.minimumNetworkScale)
        networkSparkline.series = [
            .init(values: receivedHistory.values, color: NSColor(panel: palette.accent)),
            .init(values: sentHistory.values, color: NSColor(panel: palette.success)),
        ]
    }

    private func renderBattery(_ battery: BatteryStatus?) {
        batteryCard.isHidden = battery == nil
        guard let battery else { return }
        batteryCard.valueLabel.stringValue = "\(battery.percent) %"
        let color =
            battery.percent <= 10 ? palette.danger : battery.percent <= 20 ? palette.warning : palette.success
        batteryMeter.segments = [.init(fraction: Double(battery.percent) / 100, color: NSColor(panel: color))]
        batteryLabel.stringValue = SystemFormat.battery(battery)
    }

    private func renderMac(_ summary: SystemSummary?, memory: MemoryStatus?) {
        guard let summary else { return }
        macCard.isHidden = false
        macCard.toolTip = summary.hostName.isEmpty ? nil : "\(Copy.hostName): \(summary.hostName)"
        modelRow.valueLabel.stringValue = summary.displayModelName
        modelRow.toolTip = summary.modelName
        chipRow.isHidden = summary.chipName == nil
        chipRow.valueLabel.stringValue = summary.chipName ?? Copy.noData
        installedMemoryRow.isHidden = memory == nil
        installedMemoryRow.valueLabel.stringValue = memory.map { SystemFormat.installedMemory($0.total) } ?? Copy.noData
        versionRow.valueLabel.stringValue = summary.osVersion
        versionRow.toolTip = summary.osBuild.map { "\(Copy.build) \($0)" }
        uptimeRow.valueLabel.stringValue = SystemFormat.uptime(summary.uptime)
    }
}
