import SwiftUI

extension AppModel {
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
