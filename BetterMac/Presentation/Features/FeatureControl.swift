import Foundation

extension AppModel {
    func isFeatureEnabled(_ feature: Feature) -> Bool {
        !feature.canDisable || !hiddenFeatures.contains(feature)
    }

    func isTransitioning(_ feature: Feature) -> Bool {
        (feature == .battery && batteryFeatureTransitioning) ||
        (feature == .turbine && fanFeatureTransitioning)
    }

    func canChangeFeature(_ feature: Feature) -> Bool {
        guard !unsupportedFeatures.contains(feature), helperBatchStage == nil else { return false }
        switch feature {
        case .battery, .turbine: return !helperControlBusy
        case .display: return !changingDisplayProfile
        case .caffeine, .network, .conversion: return true
        case .overview, .appearance, .appSettings: return false
        }
    }

    func setFeatureEnabled(_ feature: Feature, enabled: Bool) {
        guard canChangeFeature(feature), isFeatureEnabled(feature) != enabled else { return }
        switch feature {
        case .battery:
            if enabled { beginBatteryFeatureActivation() }
            else { beginBatteryFeatureDeactivation() }
        case .turbine:
            if enabled { beginFanFeatureActivation() }
            else if fanHelperState == .enabled { beginFanFeatureDeactivation() }
            else { finishFanDeactivation() }
        case .display: setDisplayFeatureEnabled(enabled)
        case .network: setNetworkFeatureEnabled(enabled)
        case .conversion:
            conversion.setEnabled(enabled)
            recordFeature(.conversion, enabled: enabled)
        case .caffeine:
            recordFeature(.caffeine, enabled: enabled)
            if !enabled { stopPreventSleep() }
        case .overview, .appearance, .appSettings: break
        }
    }
}
