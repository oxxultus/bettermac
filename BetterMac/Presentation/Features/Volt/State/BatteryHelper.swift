import SwiftUI

extension AppModel {
    var batteryPolicyNeedsUpdate: Bool { batteryHelperState == .enabled && batteryHelperRevision < 7 }
    // Keep charge limits available during handoff. Older helpers block manual sleep during discharge.
    var dischargeNeedsUpdate: Bool { batteryHelperState == .enabled && batteryHelperRevision < 10 }

    func probeBatteryHelper(synchronizeOnSuccess: Bool = false) {
        guard MacHardware.current.hasInternalBattery, services.environment.hasTeam, !batteryHelperUpdateInProgress else { return }
        batteryProbeGeneration += 1
        let generation = batteryProbeGeneration
        guard batteryHelperState == .enabled else {
            batteryHelperResponsive = false
            batteryHelperControlAvailable = false
            return
        }
        services.battery.probe { [weak self] responsive, controlAvailable, message in
            Task { @MainActor in
                guard let self, self.batteryProbeGeneration == generation, !self.batteryHelperUpdateInProgress else { return }
                if self.batteryHelperResponsive != responsive { self.batteryHelperResponsive = responsive }
                if self.batteryHelperControlAvailable != controlAvailable { self.batteryHelperControlAvailable = controlAvailable }
                if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                if controlAvailable && synchronizeOnSuccess && !self.batteryPolicyNeedsUpdate { self.synchronizeBatteryPolicy() }
            }
        }
    }

    private func synchronizeBatteryPolicy() {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "BatterySettingsSaved") else {
            scheduleBatteryPolicyApply(reportResult: false)
            return
        }
        services.battery.currentPolicy { [weak self] enabled, upper, lower, temperature, autoDischarge, calibration in
            Task { @MainActor in
                guard let self, self.isFeatureEnabled(.battery), !self.batteryFeatureDisabling else { return }
                self.chargeLimit = Double(upper)
                self.batteryProtection = enabled
                self.thermalLimit = min(max(temperature, 35), 45)
                self.thermalProtection = temperature > 0
                self.sailingRange = Double(max(5, min(20, upper - lower)))
                self.sailingMode = upper - lower > 5
                self.autoDischarge = autoDischarge
                self.calibrationMode = calibration
                defaults.set(true, forKey: "BatterySettingsSaved")
                self.saveBatterySettings()
                self.scheduleBatteryPolicyApply(reportResult: false)
            }
        } onError: { [weak self] error in
            Task { @MainActor in self?.systemMessage = "저장된 배터리 정책을 불러오지 못했습니다: \(error.localizedDescription)" }
        }
    }

    func saveBatterySettings() {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "BatterySettingsSaved")
        defaults.set(chargeLimit, forKey: "BatteryChargeLimit")
        defaults.set(batteryProtection, forKey: "BatteryProtection")
        defaults.set(allowChargeLimitsBelow80, forKey: "BatteryAllowLimitsBelow80")
        defaults.set(thermalProtection, forKey: "BatteryThermalProtection")
        defaults.set(thermalLimit, forKey: "BatteryThermalLimit")
        defaults.set(sailingMode, forKey: "BatterySailingMode")
        defaults.set(sailingRange, forKey: "BatterySailingRange")
        defaults.set(autoDischarge, forKey: "BatteryAutoDischarge")
        defaults.set(clamshellDischarge, forKey: "BatteryClamshellDischarge")
        defaults.set(autoDischargeTarget, forKey: "BatteryAutoDischargeTarget")
        defaults.set(calibrationMode, forKey: "BatteryCalibrationMode")
    }

    func installBatteryHelper() {
        manageHelpers(.setup)
    }

    func reinstallBatteryHelper() {
        if services.environment.isLegacy(.battery) { manageHelpers(.setup); return }
        performBatteryHelperInstall()
    }

    func performBatteryHelperInstall(
        completion: ((Bool, String) -> Void)? = nil
    ) {
        guard MacHardware.current.hasInternalBattery else {
            completion?(false, "이 Mac에 내장 배터리가 없습니다.")
            return
        }
        guard !batteryHelperUpdateInProgress, !fanHelperUpdateInProgress else {
            completion?(false, "다른 헬퍼 작업이 진행 중입니다.")
            return
        }
        batteryProbeGeneration += 1
        batteryPolicyApplyTask?.cancel()
        batteryHelperUpdateStage = "관리자 승인 대기 중"
        batteryHelperUpdateInProgress = true
        Task { [weak self, services] in
            let result = await Task { try await services.battery.install() }.result
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.batteryHelperUpdateStage = "Helper 연결 확인 중"
                    self.batteryHelperState = services.battery.state
                    self.batteryHelperUpdateAvailable = services.battery.updateAvailable
                    self.batteryHelperRevision = services.battery.revision
                    services.battery.probe { [weak self] responsive, controlAvailable, message in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            if self.batteryHelperResponsive != responsive { self.batteryHelperResponsive = responsive }
                            if self.batteryHelperControlAvailable != controlAvailable { self.batteryHelperControlAvailable = controlAvailable }
                            if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                            self.batteryHelperUpdateInProgress = false
                            self.syncLidTimer()
                            let resultMessage = controlAvailable
                                ? "충전 제어 준비 완료"
                                : (responsive
                                   ? "이 Mac에서는 충전을 직접 제어할 수 없습니다."
                                   : "충전 제어가 응답하지 않습니다. 설정의 앱 관리에서 연결을 확인하세요.")
                            if !controlAvailable { self.recordNotification(resultMessage, kind: .warning) }
                            completion?(controlAvailable, resultMessage)
                            if controlAvailable && completion == nil { self.synchronizeBatteryPolicy() }
                        }
                    }
                case .failure(let error):
                    self.batteryHelperUpdateInProgress = false
                    self.batteryHelperState = services.battery.state
                    self.batteryHelperUpdateAvailable = services.battery.updateAvailable
                    let message = Self.maintenanceError(error, action: "배터리 헬퍼 설치")
                    self.systemMessage = message
                    completion?(false, message)
                }
            }
        }
    }

    static func maintenanceError(_ error: Error, action: String) -> String {
        if (error as? CocoaError)?.code == .userCancelled { return "\(action) 취소됨" }
        return "\(action) 실패: \(error.localizedDescription)"
    }

    func uninstallBatteryHelper() {
        guard !helperBusy else { return }
        batteryProbeGeneration += 1
        batteryPolicyApplyTask?.cancel()
        batteryHelperUpdateStage = "충전 기본 상태 복구 중"
        batteryHelperUpdateInProgress = true
        guard !nativeChargeLimitAvailable || services.battery.setNativeLimit(100) == nil else {
            batteryHelperUpdateInProgress = false
            systemMessage = "macOS 충전 설정 복구 실패 · 기존 헬퍼 유지"
            return
        }
        services.battery.restore { [weak self] success, message in
            Task { @MainActor in
                guard let self else { return }
                do {
                    guard success else { throw ServiceError("충전 제어 복구 실패: \(message)") }
                    self.batteryHelperUpdateStage = "관리자 승인 대기 중"
                    try await self.services.battery.uninstall()
                    self.batteryHelperUpdateInProgress = false
                    self.batteryHelperState = .notInstalled
                    self.batteryHelperUpdateAvailable = false
                    self.batteryHelperResponsive = false
                    self.batteryHelperControlAvailable = false
                    self.batteryHelperRevision = 0
                    self.batteryHelperDiagnostic = ""
                    self.recordFeature(.battery, enabled: false)
                    self.batteryFeatureRequested = false
                    self.systemMessage = "배터리 헬퍼 제거 완료 · 기본 충전 설정 복구됨"
                } catch {
                    self.batteryHelperUpdateInProgress = false
                    let reason = Self.maintenanceError(error, action: "배터리 헬퍼 제거")
                    self.systemMessage = reason
                    if self.isFeatureEnabled(.battery) {
                        self.applyBatteryPolicy(reportResult: false, recoveringRemoval: true) { [weak self] ok, detail in
                            self?.systemMessage = ok ? reason + " · 기존 정책 재적용됨" : reason + " · 정책 복구 실패: " + detail
                        }
                    }
                }
            }
        }
    }
}
