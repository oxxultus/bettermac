import Foundation
import BetterMacDomain

struct BatterySample: Identifiable {
    let id = UUID()
    let date: Date
    let level: Int
    let temperature: Double?
}

extension AppModel {
    var displayedChargeLimit: Int {
        let minimum = nativeChargeLimitAvailable && !allowChargeLimitsBelow80 ? 80 : 30
        return max(minimum, Int(chargeLimit.rounded()))
    }
    var batteryPowerState: BatteryPowerState {
        let automatic = isProtectionActive && autoDischarge && !calibrationMode && hasChargingTelemetry
        return BatteryPowerState(source: batteryState, charging: isBatteryCharging, current: batteryCurrentMilliAmps,
                                 adapterPresent: batteryAdapterPresent, level: batteryLevel,
                                 automaticDischargeLimit: automatic ? displayedChargeLimit : nil)
    }
    var batteryPowerHelp: String {
        batteryPowerState == .automatic ? "어댑터 연결 · 상한 \(displayedChargeLimit)% 초과 · 방전 중"
            : batteryLimitObservation.message ?? batteryPowerStatus
    }
    var batteryPowerStatus: String { batteryPowerState.rawValue }

    func refreshBattery() {
        guard isFeatureEnabled(.battery) else { return }
        let battery = services.battery.snapshot()
        if batteryLevel != battery.level { batteryLevel = battery.level }
        if batteryState != battery.state { batteryState = battery.state }
        if cycleCount != battery.cycleCount { cycleCount = battery.cycleCount }
        if batteryHealth != battery.healthPercent { batteryHealth = battery.healthPercent }
        if batteryTemperature != battery.temperature { batteryTemperature = battery.temperature }
        if isBatteryCharging != battery.isCharging { isBatteryCharging = battery.isCharging }
        if batteryVoltageMilliVolts != battery.voltageMilliVolts { batteryVoltageMilliVolts = battery.voltageMilliVolts }
        if batteryCurrentMilliAmps != battery.currentMilliAmps { batteryCurrentMilliAmps = battery.currentMilliAmps }
        if batteryAdapterPresent != battery.adapterPresent { batteryAdapterPresent = battery.adapterPresent }
        if hasChargingTelemetry != battery.hasChargingTelemetry { hasChargingTelemetry = battery.hasChargingTelemetry }
        observeBatteryLimit(battery)
        let lastSample = batteryHistory.last
        let temperatureChanged = abs((lastSample?.temperature ?? -100) - (battery.temperature ?? -100)) >= 0.1
        if battery.state != "알 수 없음",
           lastSample?.level != battery.level || temperatureChanged || Date().timeIntervalSince(lastBatteryHistoryDate) >= 60 {
            batteryHistory.append(BatterySample(date: .now, level: battery.level, temperature: battery.temperature))
            lastBatteryHistoryDate = .now
            if batteryHistory.count > 60 { batteryHistory.removeFirst(batteryHistory.count - 60) }
        }
    }
}
