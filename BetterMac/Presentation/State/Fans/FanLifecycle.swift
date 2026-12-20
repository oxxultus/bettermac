import SwiftUI

extension AppModel {
    func installFanHelper() {
        manageHelpers(.setup)
    }

    func reinstallFanHelper() {
        if services.environment.isLegacy(.fan) { manageHelpers(.setup); return }
        performFanHelperInstall()
    }

    private func performFanHelperInstall() {
        guard !helperBusy, !unsupportedFeatures.contains(.turbine) else { return }
        fanLifecycleGeneration += 1
        fanHelperUpdateInProgress = true
        if fanHelperState == .enabled, fanFeatureRequested, fanManualModes.values.contains(true) || fanCurveEnabled {
            fanHelperUpdateStage = "팬 자동 제어 복구 중"
            services.fans.restore { [weak self] success, message in
                Task { @MainActor in
                    guard let self else { return }
                    guard success else {
                        self.fanHelperUpdateInProgress = false
                        self.systemMessage = "팬 자동 제어 복구 실패 · 기존 헬퍼 유지: \(message)"
                        return
                    }
                    try? await Task.sleep(for: .seconds(3))
                    self.installPreparedFanHelper()
                }
            }
        } else {
            installPreparedFanHelper()
        }
    }

    private func installPreparedFanHelper() {
        fanHelperUpdateStage = "관리자 승인 대기 중"
        fanAppliedTargets.removeAll()
        restoredFanControlAfterLaunch = false
        Task { [weak self, services = self.services] in
            let result = await Task { try await services.fan.install() }.result
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.fanHelperUpdateStage = "팬 연결 확인 중"
                    self.fanHelperState = services.fan.state
                    self.fanHelperUpdateAvailable = services.fan.updateAvailable
                    self.fanHelperResponsive = false
                    guard !self.fanHelperUpdateAvailable else {
                        self.fanHelperUpdateInProgress = false
                        self.systemMessage = "설치된 팬 헬퍼 버전을 확인하지 못해 센서 조회를 중단했습니다."
                        return
                    }
                    services.fan.snapshot { [weak self] snapshotResult in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            self.fanHelperUpdateInProgress = false
                            if case .success(let snapshot) = snapshotResult {
                                self.fanHelperResponsive = true
                                if self.fans != snapshot.fans { self.fans = snapshot.fans }
                                if self.thermalSensors != snapshot.sensors { self.thermalSensors = snapshot.sensors }
                                if snapshot.fans.isEmpty {
                                    self.fanDiagnostic = snapshot.fanDiagnostic
                                    self.systemMessage = "팬 헬퍼 설치됨 · 팬 센서 응답을 기다리고 있습니다."
                                } else {
                                    self.refreshThermals()
                                    self.systemMessage = "팬 헬퍼 연결 확인 완료"
                                }
                            } else {
                                self.systemMessage = "Fan Helper 설치됨 · 팬 연결을 확인하세요."
                            }
                        }
                    }
                case .failure(let error):
                    self.fanHelperUpdateInProgress = false
                    self.fanHelperState = services.fan.state
                    self.resumeAfterFanMaintenance(error, action: "팬 헬퍼 설치")
                }
            }
        }
    }

    private func resumeAfterFanMaintenance(_ error: Error, action: String) {
        let reason = Self.maintenanceError(error, action: action)
        systemMessage = reason
        guard fanFeatureRequested, fanHelperState == .enabled else { return }
        fanAppliedTargets.removeAll()
        if fanHelperUpdateAvailable && (fanManualModes.values.contains(true) || fanCurveEnabled) && !fans.isEmpty {
            fanFeatureTransitioning = true
            restoreSavedFanSettings { [weak self] ok, detail in
                Task { @MainActor in
                    guard let self else { return }
                    self.fanFeatureTransitioning = false
                    self.systemMessage = ok ? reason + " · 기존 팬 설정 재적용됨" : reason + " · 팬 설정 복구 실패: " + detail
                    self.refreshThermals()
                }
            }
        } else {
            restoredFanControlAfterLaunch = false
            refreshThermals()
        }
    }

    func uninstallFanHelper() {
        guard !helperBusy else { return }
        removingFanHelper = true
        beginFanFeatureDeactivation()
    }

    func beginFanFeatureActivation() {
        guard !fanFeatureTransitioning, !fanHelperUpdateInProgress else { return }
        fanAppliedTargets.removeAll()
        fanLifecycleGeneration += 1
        fanSnapshotFailureCount = 0
        disabledFeatures.remove(.turbine)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        fanFeatureRequested = true
        fanFeatureDisabling = false
        fanActivationAttempt = 0
        fanActivationProbeInFlight = false
        fanFeatureTransitioning = fanHelperState == .enabled && !fanHelperUpdateAvailable
        if fanHelperState == .notInstalled { manageHelpers(.setup, automatic: true) }
        if fanFeatureTransitioning { refreshThermals() }
    }

    func beginFanFeatureDeactivation() {
        guard !fanFeatureTransitioning, !fanHelperUpdateInProgress else { return }
        fanLifecycleGeneration += 1
        pendingFanPreset?.completion(false)
        pendingFanPreset = nil
        fanFeatureTransitioning = true
        fanFeatureDisabling = true
        fanActivationAttempt = 0
        attemptFanFeatureDeactivation()
    }

    func finishFanDeactivation() {
        disabledFeatures.insert(.turbine)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        fanFeatureRequested = false
    }

    private func attemptFanFeatureDeactivation() {
        guard fanFeatureTransitioning, fanFeatureDisabling else { return }
        if fanPresetInFlight || fanWritesInFlight > 0 || fanSnapshotInFlight {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.attemptFanFeatureDeactivation()
            }
            return
        }
        services.fans.restore { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.fanFeatureTransitioning, self.fanFeatureDisabling else { return }
                if success {
                    // SMC accepts automatic-mode writes before the controller has
                    // fully settled. Keep controls locked through that cooldown.
                    try? await Task.sleep(for: .seconds(3))
                    guard self.fanFeatureTransitioning, self.fanFeatureDisabling else { return }
                    self.fanAppliedTargets.removeAll()
                    if self.removingFanHelper {
                        Task { [weak self, services = self.services] in
                            let result = await Task { try await services.fan.uninstall() }.result
                            Task { @MainActor in
                                guard let self else { return }
                                self.removingFanHelper = false
                                self.fanFeatureDisabling = false
                                self.fanFeatureTransitioning = false
                                switch result {
                                case .success:
                                    self.finishFanDeactivation()
                                    self.fanHelperResponsive = false
                                    self.fanHelperState = .notInstalled
                                    self.fanHelperUpdateAvailable = false
                                    self.fans = []
                                    self.thermalSensors = []
                                    self.systemMessage = "Fan Helper 제거 완료 · 자동 팬 제어 복구됨"
                                case .failure(let error):
                                    self.resumeAfterFanMaintenance(error, action: "팬 헬퍼 제거")
                                }
                            }
                        }
                        return
                    }
                    self.finishFanDeactivation()
                    self.fanFeatureDisabling = false
                    self.fanFeatureTransitioning = false
                } else if self.fanActivationAttempt < 1 {
                    self.fanActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.attemptFanFeatureDeactivation()
                } else {
                    self.fanActivationAttempt = 0
                    self.removingFanHelper = false
                    self.fanFeatureDisabling = false
                    self.fanFeatureTransitioning = false
                    self.recordNotification("팬 자동 제어 복구 실패: \(message)", kind: .error)
                }
            }
        }
    }
}
