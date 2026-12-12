import Testing

@testable import SystemProbe
@testable import TerminalPanels

struct SystemFormatTests {
    private static let minute: Double = 60
    private static let hour: Double = 3_600
    private static let day: Double = 86_400
    private static let uptimes: [(Double, String)] = [
        (30, "hace menos de un minuto"),
        (minute, "hace 1 minuto"),
        (125, "hace 2 minutos"),
        (hour, "hace 1 hora"),
        (3 * hour + 4 * minute, "hace 3 horas"),
        (day + 5 * hour, "hace 1 día"),
        (4 * day + 1 * hour, "hace 4 días"),
        (-5, "hace menos de un minuto"),
        (.nan, "hace menos de un minuto"),
    ]

    @Test(arguments: uptimes)
    func formatsUptime(seconds: Double, expected: String) {
        #expect(SystemFormat.uptime(seconds) == expected)
    }

    @Test func formatsPercentages() {
        #expect(SystemFormat.percent(0.426) == "43 %")
        #expect(SystemFormat.percent(.nan) == "0 %")
        #expect(SystemFormat.cpuPercent(1.234) == "123,4")
        #expect(SystemFormat.cpuPercent(-1) == "0,0")
    }

    @Test func captionsTheCoreBarsInTheirOrder() {
        let kinds = Array(repeating: CoreKind.efficiency, count: 6) + Array(repeating: .performance, count: 4)
        #expect(
            SystemFormat.coreCaption(total: 10, kinds: kinds, performance: 4, efficiency: 6)
                == "Por núcleo · 6 eficientes + 4 rápidos")
        #expect(
            SystemFormat.coreCaption(total: 10, kinds: [], performance: 4, efficiency: 6)
                == "Por núcleo · 4 rápidos + 6 eficientes")
        #expect(SystemFormat.coreCaption(total: 8, kinds: [], performance: nil, efficiency: nil) == "Por núcleo · 8")
        #expect(SystemFormat.coreCaption(total: 8, kinds: [], performance: 4, efficiency: 6) == "Por núcleo · 8")
        #expect(
            SystemFormat.coreCaption(total: 2, kinds: [.performance, .performance], performance: nil, efficiency: nil)
                == "Por núcleo · 2")
    }

    @Test func formatsMemoryInBinaryUnits() {
        #expect(SystemFormat.memory(17_179_869_184) == "16,0 GB")
        #expect(SystemFormat.memory(341_344_256) == "326 MB")
        #expect(SystemFormat.memory(512) == "512 B")
        #expect(SystemFormat.usage(used: 8_589_934_592, total: 34_359_738_368) == "8,0 GB de 32,0 GB")
    }

    @Test func formatsInstalledMemoryInBinaryGigabytes() {
        #expect(SystemFormat.installedMemory(17_179_869_184) == "16 GB")
        #expect(SystemFormat.installedMemory(25_769_803_776) == "24 GB")
    }

    @Test func subtitlesTheGPU() {
        #expect(SystemFormat.gpuSubtitle(name: "Apple M4", cores: 10) == "Apple M4 · 10 núcleos")
        #expect(SystemFormat.gpuSubtitle(name: "Apple M4", cores: nil) == "Apple M4")
        #expect(SystemFormat.gpuSubtitle(name: nil, cores: 1) == "1 núcleo")
        #expect(SystemFormat.gpuSubtitle(name: nil, cores: nil) == "")
    }

    @Test func formatsMemoryPressure() {
        #expect(SystemFormat.pressure(.normal) == "normal")
        #expect(SystemFormat.pressure(.warning) == "advertencia")
        #expect(SystemFormat.pressure(.critical) == "crítica")
    }

    @Test func formatsBattery() {
        let charging = BatteryStatus(percent: 50, isCharging: true, isPluggedIn: true, minutesRemaining: 75)
        #expect(SystemFormat.battery(charging) == "Cargando · llena en 1 h 15 min")
        let draining = BatteryStatus(percent: 50, isCharging: false, isPluggedIn: false, minutesRemaining: 190)
        #expect(SystemFormat.battery(draining) == "Con batería · quedan 3 h 10 min")
        let full = BatteryStatus(percent: 100, isCharging: false, isPluggedIn: true, minutesRemaining: nil)
        #expect(SystemFormat.battery(full) == "Conectada")
    }

    @Test func formatsDiskSpace() {
        #expect(SystemFormat.freeSpace(available: 120_000_000_000, total: 500_000_000_000) == "120 GB libres de 500 GB")
        #expect(SystemFormat.free(512_000_000) == "512 MB libres")
    }
}
