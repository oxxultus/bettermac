import SwiftUI

extension AppModel {
    func refresh(refreshDisplays: Bool = true, periodic: Bool = false) {
        defer { publishWidgetState() }
        let needsPolicySync = batteryHelperState != .enabled || batteryPolicyNeedsUpdate
        refreshBattery()
        if refreshDisplays { reloadDisplays() }

        if !periodic || selectedFeature == .overview || selectedFeature == .network || selectedFeature == .appearance
            || presentedControls.contains(.network) {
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
                if isFeatureEnabled(.battery) { probeBatteryHelper(synchronizeOnSuccess: needsPolicySync) }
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
        if !periodic || pollTick.isMultiple(of: 6) || selectedFeature == .overview || selectedFeature == .turbine || selectedFeature == .appearance || fanCurveEnabled
            || presentedControls.contains(.turbine) {
            refreshThermals()
        }
    }
}
