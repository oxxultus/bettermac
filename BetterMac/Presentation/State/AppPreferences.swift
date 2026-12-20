import SwiftUI

extension AppModel {
    func setLaunchAtLogin(_ value: Bool) {
        launchAtLogin = value
        perform { try MacLogin.setLaunchAtLogin(value) }
    }
}
