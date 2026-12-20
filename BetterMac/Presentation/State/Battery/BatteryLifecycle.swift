import SwiftUI

extension AppModel {
    func beginBatteryFeatureDeactivation() {
        guard !batteryFeatureTransitioning else { return }
        renewDischarge(active: false)
        batteryLimitObservation.begin(target: nil, now: ProcessInfo.processInfo.systemUptime)
        batteryPolicyApplyTask?.cancel()
        batteryFeatureTransitioning = true
        batteryFeatureDisabling = true
        batteryDeactivationAttempt = 0
        batteryDeactivationStartedAt = .now
        let nativeSuccess = !nativeChargeLimitAvailable || services.battery.setNativeLimit(100) == nil
        guard batteryHelperState == .enabled else {
            finishBatteryFeatureDeactivation(nativeSuccess: nativeSuccess, helperSuccess: true, message: "")
            return
        }
        services.battery.restore { [weak self] helperSuccess, message in
            Task { @MainActor in
                self?.finishBatteryFeatureDeactivation(nativeSuccess: nativeSuccess, helperSuccess: helperSuccess, message: message)
            }
        }
    }

    func beginBatteryFeatureActivation() {
        guard !batteryFeatureTransitioning else { return }
        batteryFeatureTransitioning = true
        batteryFeatureDisabling = false
        batteryActivationAttempt = 0
        disabledFeatures.remove(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = true
        guard batteryHelperState == .enabled else {
            batteryFeatureTransitioning = false
            if batteryHelperState == .notInstalled { manageHelpers(.setup, automatic: true) }
            return
        }
        if batteryPolicyNeedsUpdate && services.environment.isLegacy(.battery) {
            batteryFeatureTransitioning = false
            manageHelpers(.setup)
            return
        }
        if batteryPolicyNeedsUpdate {
            performBatteryHelperInstall { [weak self] success, message in
                Task { @MainActor in
                    guard let self, self.batteryFeatureTransitioning else { return }
                    if success {
                        self.attemptBatteryFeatureActivation()
                    } else {
                        self.finishFailedBatteryFeatureActivation(message: message)
                    }
                }
            }
            return
        }
        attemptBatteryFeatureActivation()
    }

    private func finishFailedBatteryFeatureActivation(message: String) {
        disabledFeatures.insert(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = false
        batteryActivationAttempt = 0
        batteryFeatureTransitioning = false
        batteryFeatureDisabling = false
        systemMessage = "충전 관리 준비 실패 · 볼트 기능을 켜지 못했습니다: \(message)"
    }

    private func attemptBatteryFeatureActivation() {
        guard batteryFeatureTransitioning else { return }
        applyBatteryPolicy(reportResult: false) { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.batteryFeatureTransitioning else { return }
                if success {
                    // The XPC reply acknowledges settings, not hardware enforcement.
                    // Bound the blocking phase; retain an inline pending/delayed state afterwards.
                    for _ in 0..<15 {
                        self.observeBatteryLimit(self.services.battery.snapshot())
                        if self.batteryLimitObservation.state != .waiting { break }
                        try? await Task.sleep(for: .seconds(2))
                        guard self.batteryFeatureTransitioning, !self.batteryFeatureDisabling else { return }
                    }
                    self.refresh(refreshDisplays: false)
                    self.batteryActivationAttempt = 0
                    self.batteryFeatureTransitioning = false
                } else if self.batteryActivationAttempt < 5 {
                    self.batteryActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.attemptBatteryFeatureActivation()
                } else {
                    self.finishFailedBatteryFeatureActivation(message: message)
                }
            }
        }
    }

    private func finishBatteryFeatureDeactivation(nativeSuccess: Bool, helperSuccess: Bool, message: String) {
        guard batteryFeatureTransitioning else { return }
        guard nativeSuccess, helperSuccess else {
            batteryFeatureTransitioning = false
            batteryFeatureDisabling = false
            batteryDeactivationStartedAt = nil
            systemMessage = "충전 기본 상태 복구 실패 · 볼트 기능을 유지합니다: \(message)"
            return
        }
        guard nativeChargeLimitAvailable else {
            completeBatteryFeatureDeactivation()
            return
        }
        verifyBatteryFeatureDeactivation()
    }

    private func verifyBatteryFeatureDeactivation() {
        guard batteryFeatureTransitioning else { return }
        let (currentLimit, error) = services.battery.currentNativeLimit()
        let restoreSettled = batteryDeactivationStartedAt.map { Date().timeIntervalSince($0) >= 12 } ?? false
        if error == nil, currentLimit == 100, restoreSettled {
            completeBatteryFeatureDeactivation()
            return
        }
        guard batteryDeactivationAttempt < 40 else {
            batteryFeatureTransitioning = false
            batteryFeatureDisabling = false
            batteryDeactivationAttempt = 0
            batteryDeactivationStartedAt = nil
            let detail = error?.localizedDescription ?? "현재 제한 \(currentLimit)%"
            systemMessage = "충전 기본 상태 복구 확인 실패 · 볼트 기능을 유지합니다: \(detail)"
            return
        }
        batteryDeactivationAttempt += 1
        if batteryDeactivationAttempt.isMultiple(of: 4) {
            _ = services.battery.setNativeLimit(100)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.verifyBatteryFeatureDeactivation()
        }
    }

    private func completeBatteryFeatureDeactivation() {
        guard batteryFeatureTransitioning else { return }
        batteryDeactivationAttempt = 0
        batteryDeactivationStartedAt = nil
        batteryFeatureTransitioning = false
        batteryFeatureDisabling = false
        disabledFeatures.insert(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = false
    }
}
