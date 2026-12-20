import SwiftUI

extension AppModel {
    func refreshThermals() {
        // Older helpers leak an IOHID connection on each snapshot.
        guard services.environment.hasTeam, !fanHelperUpdateAvailable, fanFeatureRequested, !fanFeatureDisabling,
              !fanHelperUpdateInProgress, fanHelperState == .enabled,
              !fanSnapshotInFlight else { return }
        fanSnapshotInFlight = true
        let generation = fanLifecycleGeneration
        services.fan.snapshot { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.fanSnapshotInFlight = false
                defer {
                    self.publishWidgetState(force: self.widgetFanRefreshPending)
                    self.widgetFanRefreshPending = false
                }
                guard generation == self.fanLifecycleGeneration,
                      self.fanFeatureRequested, !self.fanFeatureDisabling else { return }
                switch result {
                case .success(let snapshot):
                    if snapshot.helperSessionID != self.fanHelperSessionID {
                        self.fanHelperSessionID = snapshot.helperSessionID
                        self.fanAppliedTargets.removeAll()
                        self.restoredFanControlAfterLaunch = false
                    }
                    self.fanSnapshotFailureCount = 0
                    if !self.fanHelperResponsive { self.fanHelperResponsive = true }
                    let sensors = snapshot.sensors.sorted {
                        let nameOrder = $0.name.localizedStandardCompare($1.name)
                        return nameOrder == .orderedSame ? $0.id < $1.id : nameOrder == .orderedAscending
                    }
                    if self.thermalSensors != sensors { self.thermalSensors = sensors }
                    if self.fans != snapshot.fans { self.fans = snapshot.fans }
                    if self.fanDiagnostic != snapshot.fanDiagnostic { self.fanDiagnostic = snapshot.fanDiagnostic }
                    for fan in snapshot.fans where self.fanTargets[fan.id] == nil { self.fanTargets[fan.id] = Double(fan.currentRPM) }
                    if self.fanFeatureTransitioning {
                        if !self.fanFeatureDisabling { self.verifyFanControlReady() }
                        return
                    }
                    // A missing sensor can be transient. Never persist OFF or restore on a read-only snapshot.
                    guard !self.fanHelperUpdateAvailable, self.fans.contains(where: \.controllable) else { return }
                    if !self.restoredFanControlAfterLaunch, self.hasPersistedFanControl {
                        self.restoredFanControlAfterLaunch = true
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(700))
                            guard let self, generation == self.fanLifecycleGeneration,
                                  self.fanFeatureRequested, !self.fanFeatureTransitioning, self.fans.contains(where: \.controllable) else { return }
                            if self.fanCurveEnabled {
                                self.applyFanCurveIfNeeded()
                            } else {
                                let savedTargets = Dictionary(uniqueKeysWithValues: self.fans.compactMap { fan in
                                    fan.controllable && self.fanManualModes[fan.id] == true ? self.fanTargets[fan.id].map { (fan.id, Int($0)) } : nil
                                })
                                if savedTargets.isEmpty { self.setAllFansAutomatic() }
                                else { self.applyFanTargets(savedTargets, notifyOnSuccess: false) { _ in } }
                            }
                        }
                    } else {
                        self.applyFanCurveIfNeeded()
                    }
                case .failure(let error):
                    self.fanAppliedTargets.removeAll()
                    self.fanHelperResponsive = false
                    self.fanSnapshotFailureCount += 1
                    if self.fanSnapshotFailureCount < 3 {
                        let retryDelay = 500 * self.fanSnapshotFailureCount
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(retryDelay))
                            self?.refreshThermals()
                        }
                    } else {
                        self.fanFeatureTransitioning = false
                        self.systemMessage = "터빈 센서 읽기 실패: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func verifyFanControlReady() {
        guard !fanActivationProbeInFlight else { return }
        guard !fanHelperUpdateAvailable else {
            fanFeatureTransitioning = false
            systemMessage = "저장된 팬 제어를 적용하려면 팬 헬퍼를 업데이트하세요."
            return
        }
        if !fans.isEmpty, !fans.contains(where: \.controllable) {
            fanFeatureTransitioning = false
            systemMessage = "이 Mac에서는 팬 속도만 확인할 수 있습니다."
            return
        }
        guard fans.contains(where: { $0.controllable && $0.maximumRPM > $0.minimumRPM }) else {
            if fanActivationAttempt < 12 {
                fanActivationAttempt += 1
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(750))
                    self?.refreshThermals()
                }
            } else {
                fanActivationAttempt = 0
                fanFeatureTransitioning = false
                systemMessage = "팬 모니터 준비 시간이 초과되었습니다. 터빈을 다시 켜 주세요."
            }
            return
        }
        fanActivationProbeInFlight = true
        restoreSavedFanSettings { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.fanFeatureTransitioning else { return }
                self.fanActivationProbeInFlight = false
                if success {
                    self.fanActivationAttempt = 0
                    self.restoredFanControlAfterLaunch = true
                    self.fanFeatureTransitioning = false
                    self.refreshThermals()
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(1))
                        self?.refreshThermals()
                        try? await Task.sleep(for: .seconds(2))
                        self?.refreshThermals()
                    }
                } else if self.fanActivationAttempt < 1 {
                    self.fanActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.refreshThermals()
                } else {
                    self.fanActivationAttempt = 0
                    self.fanFeatureTransitioning = false
                    self.systemMessage = "팬 제어 준비 실패: \(message)"
                }
            }
        }
    }

    func refreshFanMonitorBurst(seconds: Int) {
        fanMonitorRefreshTask?.cancel()
        let generation = fanLifecycleGeneration
        fanMonitorRefreshTask = Task { @MainActor [weak self] in
            for _ in 0..<seconds {
                guard !Task.isCancelled, let self, self.fanFeatureRequested,
                      !self.fanFeatureDisabling, generation == self.fanLifecycleGeneration else { return }
                self.refreshThermals()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func applyFanCurveIfNeeded() {
        guard fanFeatureRequested, !fanControlsBusy, fanCurveEnabled,
              let hottest = thermalSensors.map(\.value).max(), fanCurveHigh > fanCurveLow else { return }
        var targets: [Int: Int] = [:]
        for fan in fans where fan.controllable {
            guard let minimum = Int32(exactly: fan.minimumRPM), let maximum = Int32(exactly: fan.maximumRPM) else { continue }
            let target = bmc_fan_target(hottest, fanCurveLow, fanCurveHigh, minimum, maximum)
            guard target.isFinite else { continue }
            if fanAppliedTargets[fan.id] == nil || abs((fanAppliedTargets[fan.id] ?? 0) - target) >= 50 {
                targets[fan.id] = Int(target)
            }
        }
        if !targets.isEmpty { applyFanTargets(targets, notifyOnSuccess: false) { _ in } }
    }
}
