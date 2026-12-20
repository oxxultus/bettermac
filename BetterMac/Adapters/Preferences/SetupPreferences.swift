import Foundation

enum SetupPreferences {
    // Recognize settings written by older menu-bar versions without rewriting them.
    static func needsSetup(_ defaults: UserDefaults = .standard) -> Bool {
        let marker = "BetterMacSetupCompleted"
        if defaults.object(forKey: marker) != nil { return !defaults.bool(forKey: marker) }
        let existing = ["MenuBarNetworkSpeedAddedV1", "MenuBarTurbineAddedV1", "MenuBarItems",
                        "DisabledFeatures", "BatterySettingsSaved", "BatteryChargeLimit",
                        "MenuBarOnly", "FanTargets", "PreventSleepAlways"].contains { defaults.object(forKey: $0) != nil }
        defaults.set(existing, forKey: marker)
        return !existing
    }

    static func finish(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: "BetterMacSetupCompleted")
    }
}
