import SwiftUI

extension AppModel {
    func refresh(refreshDisplays: Bool = true, periodic: Bool = false) {
        defer { publishWidgetState() }
        let needsPolicySync = batteryHelperState != .enabled || batteryPolicyNeedsUpdate
        if MacHardware.current.hasInternalBattery {
            let battery = services.battery.snapshot()
            if batteryLevel != battery.level { batteryLevel = battery.level }
            if batteryState != battery.state { batteryState = battery.state }
            if cycleCount != battery.cycleCount { cycleCount = battery.cycleCount }
            if batteryHealth != battery.healthPercent { batteryHealth = battery.healthPercent }
            if batteryTemperature != battery.temperature { batteryTemperature = battery.temperature }
            if isBatteryCharging != battery.isCharging { isBatteryCharging = battery.isCharging }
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

        if refreshDisplays { reloadDisplays() }


        if !periodic || selectedFeature == .overview || selectedFeature == .network
            || (menuBarPresented && visibleMenuBarItems.contains(.networkSpeed)) {
            requestNetworkRefresh()
        }
        if !periodic || pollTick.isMultiple(of: 6) {
            refreshHelperRegistration()
            let launchAtLogin = MacLogin.launchesAtLogin
            if self.launchAtLogin != launchAtLogin { self.launchAtLogin = launchAtLogin }
            let available = services.battery.supportsNativeLimit
            if nativeChargeLimitAvailable != available { nativeChargeLimitAvailable = available }
            if !batteryHelperUpdateInProgress {
                let state = services.battery.state
                if batteryHelperState != state { batteryHelperState = state }
                let update = services.battery.updateAvailable
                if batteryHelperUpdateAvailable != update { batteryHelperUpdateAvailable = update }
                let revision = services.battery.revision
                if batteryHelperRevision != revision {
                    batteryHelperRevision = revision
                    syncLidTimer()
                }
                probeBatteryHelper(synchronizeOnSuccess: needsPolicySync)
            }
            if !fanHelperUpdateInProgress && !removingFanHelper {
                let state = services.fan.state
                if fanHelperState != state { fanHelperState = state; fanHelperResponsive = false }
                let update = services.fan.updateAvailable
                if fanHelperUpdateAvailable != update {
                    fanHelperUpdateAvailable = update
                    if update {
                        fanHelperResponsive = false
                        fans = []
                        thermalSensors = []
                        fanFeatureTransitioning = false
                    }
                }
            }
        }
        if periodic, selectedFeature == .battery, !pollTick.isMultiple(of: 6) { probeBatteryHelper() }
        if !periodic || pollTick.isMultiple(of: 6) || selectedFeature == .overview || selectedFeature == .turbine || fanCurveEnabled
            || (menuBarPresented && visibleMenuBarItems.contains(.turbine)) {
            refreshThermals()
        }
    }
}
