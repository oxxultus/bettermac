import SwiftUI

extension AppModel {
    func isFeatureEnabled(_ feature: Feature) -> Bool {
        !feature.canDisable || !hiddenFeatures.contains(feature)
    }

    func setFeatureEnabled(_ feature: Feature, enabled: Bool) {
        defer { publishWidgetState() }
        guard feature.canDisable, !(feature == .battery && batteryHelperUpdateInProgress) else { return }
        guard !unsupportedFeatures.contains(feature) else { return }
        if feature == .turbine {
            guard !fanControlsBusy else { return }
            if enabled { beginFanFeatureActivation() }
            else if fanHelperState == .enabled { beginFanFeatureDeactivation() }
            else { finishFanDeactivation() }
            return
        }
        if feature == .battery {
            if enabled { beginBatteryFeatureActivation() }
            else { beginBatteryFeatureDeactivation() }
            return
        }
        if enabled { disabledFeatures.remove(feature) }
        else { disabledFeatures.insert(feature) }
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        if !enabled {
            switch feature {
            case .display:
                restoreDisplay()
                MacDisplays.restoreSoftwareDisplayDimming()
            case .caffeine: stopPreventSleep()
            default: break
            }
        }
    }

    func setLaunchAtLogin(_ value: Bool) {
        launchAtLogin = value
        perform { try MacLogin.setLaunchAtLogin(value) }
    }

    func setMenuBarOnly(_ value: Bool) {
        menuBarOnly = value
        UserDefaults.standard.set(value, forKey: "MenuBarOnly")
        NSApp.setActivationPolicy(value ? .accessory : .regular)
        if !value { NSApp.activate(ignoringOtherApps: true) }
    }
}
