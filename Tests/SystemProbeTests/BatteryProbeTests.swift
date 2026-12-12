import IOKit.ps
import Testing
@testable import SystemProbe

struct BatteryProbeTests {
    @Test func readsTheBatteryWhenThereIsOne() {
        guard let status = BatteryProbe.status() else { return }
        #expect((0...100).contains(status.percent))
    }

    @Test func readsADischargingBattery() {
        let status = BatteryProbe.status(from: [
            kIOPSCurrentCapacityKey: 42, kIOPSMaxCapacityKey: 100, kIOPSIsChargingKey: false,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue, kIOPSTimeToEmptyKey: 95,
        ])
        #expect(status == BatteryStatus(percent: 42, isCharging: false, isPluggedIn: false, minutesRemaining: 95))
    }

    @Test func readsAChargingBatteryWithAnUnknownEstimate() {
        let status = BatteryProbe.status(from: [
            kIOPSCurrentCapacityKey: 80, kIOPSMaxCapacityKey: 100, kIOPSIsChargingKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSTimeToFullChargeKey: -1,
        ])
        #expect(status == BatteryStatus(percent: 80, isCharging: true, isPluggedIn: true, minutesRemaining: nil))
    }

    @Test func ignoresADescriptionWithoutCapacity() {
        #expect(BatteryProbe.status(from: [:]) == nil)
    }
}
