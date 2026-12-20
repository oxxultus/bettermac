import SwiftUI
import BetterMacDomain

extension AppModel {
    var isProtectionActive: Bool { isFeatureEnabled(.battery) && batteryProtection && chargeLimit < 100 }
    // Even the native-limit path submits a policy over XPC. Do not offer partial writes.
    var chargeEnforcementAvailable: Bool {
        MacHardware.current.hasInternalBattery && batteryHelperState == .enabled && batteryHelperControlAvailable
    }
    // The settings-based backend does not expose independent temperature or
    // restart-threshold control. Keep preferences, but do not advertise enforcement.
    var customChargeGuardsAvailable: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 }
    var thermalControlAvailable: Bool { chargeEnforcementAvailable && !batteryPolicyNeedsUpdate }
    var forcedDischargeAvailable: Bool {
        batteryHelperState == .enabled && batteryHelperResponsive
    }

    func applyBatteryPolicy(
        reportResult: Bool = true,
        attempt: Int = 0,
        recoveringRemoval: Bool = false,
        completion: ((Bool, String) -> Void)? = nil
    ) {
        guard isFeatureEnabled(.battery) else {
            completion?(false, "볼트 기능이 꺼져 있습니다.")
            return
        }
        guard !batteryHelperUpdateInProgress, !batteryFeatureDisabling else {
            completion?(false, "배터리 헬퍼 관리 중입니다.")
            return
        }
        guard !batteryPolicyNeedsUpdate || recoveringRemoval else {
            let message = "클램쉘 보호 적용을 위해 Battery Helper를 업데이트해 주세요."
            if reportResult { systemMessage = message }
            completion?(false, message)
            return
        }
        guard chargeEnforcementAvailable else {
            if reportResult { systemMessage = "배터리 Helper 설치가 필요합니다." }
            completion?(false, "배터리 Helper 설치가 필요합니다.")
            return
        }
        let native = nativeChargeLimitAvailable
        let policy = ChargePolicy(
            limit: chargeLimit, protection: batteryProtection, allowBelow80: allowChargeLimitsBelow80,
            nativeAvailable: native, thermalProtection: thermalProtection,
            temperature: thermalControlAvailable || recoveringRemoval ? thermalLimit : 0,
            sailing: sailingMode, sailingRange: sailingRange, discharge: autoDischarge,
            clamshell: clamshellDischarge, calibration: calibrationMode
        )
        services.charge.execute(policy) { [weak self] outcome in
            Task { @MainActor in
                guard let self else { return }
                switch outcome {
                case .submitted(let reply):
                    self.beginBatteryLimitObservation(limit: policy.upper)
                    let message = native
                        ? (self.calibrationMode ? "배터리 교정을 시작했습니다."
                            : self.batteryProtection ? "충전 상한 \(policy.upper)% 설정 전달됨" : "충전 관리 해제됨")
                        : reply
                    if reportResult { self.recordNotification(message, kind: .success) }
                    if !native { self.refresh(refreshDisplays: false) }
                    completion?(true, message)
                case .nativeFailure(let message):
                    if reportResult { self.systemMessage = message }
                    completion?(false, message)
                case .helperFailure(let reply):
                    if !native && attempt < 2 {
                        try? await Task.sleep(for: .seconds(1))
                        self.applyBatteryPolicy(reportResult: reportResult, attempt: attempt + 1,
                                                recoveringRemoval: recoveringRemoval, completion: completion)
                        return
                    }
                    if native {
                        self.batteryHelperControlAvailable = false
                        self.batteryHelperDiagnostic = reply
                    }
                    let message = native ? "충전 관리 적용 실패: \(reply)" : reply
                    if reportResult { self.systemMessage = message }
                    completion?(false, message)
                }
            }
        }
    }

    func scheduleBatteryPolicyApply(reportResult: Bool = true) {
        batteryPolicyApplyTask?.cancel()
        guard isFeatureEnabled(.battery), !batteryFeatureTransitioning, !batteryHelperUpdateInProgress, chargeEnforcementAvailable else { return }
        renewDischarge(active: false)
        batteryLimitObservation.begin(target: nil, now: ProcessInfo.processInfo.systemUptime)
        batteryPolicyApplyTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(reportResult ? 350 : 1_000))
            guard !Task.isCancelled else { return }
            self?.applyBatteryPolicy(reportResult: reportResult)
        }
    }

    private func beginBatteryLimitObservation(limit: Int) {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let requested = batteryProtection && !calibrationMode ? Int(chargeLimit.rounded()) : 100
        let effective = nativeChargeLimitAvailable && requested < 80 && !allowChargeLimitsBelow80 ? 80 : requested
        guard limit == effective else { return } // Ignore a reply superseded by a newer target.
        let target = batteryProtection && !calibrationMode && limit < 100 ? limit : nil
        batteryLimitObservation.begin(target: target, now: ProcessInfo.processInfo.systemUptime)
        observeBatteryLimit(services.battery.snapshot())
    }

    func renewDischarge(active: Bool) {
        guard active || dischargeRequested else { return }
        dischargeRequested = active
        dischargeGeneration += 1
        let generation = dischargeGeneration
        let external = active && clamshellDischarge && MacDisplays.hasActiveExternalDisplay(excluding: virtualScreen?.displayID)
        services.battery.renewDischarge(active: active, externalDisplay: external) { [weak self] ok, message in
            Task { @MainActor in
                guard let self, self.dischargeGeneration == generation else { return }
                if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                if !ok {
                    self.dischargeRequested = false
                    self.recordNotification("자동 방전 대기 · " + message, kind: .warning)
                }
            }
        }
    }

    func observeBatteryLimit(_ battery: BatterySnapshot) {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion != 27 {
            systemGauging = .inactive
        } else if !battery.adapterPresent || batteryLimitObservation.target == nil {
            gaugingCheckStarted = nil
            systemGauging = .unknown
        } else if now - (gaugingCheckStarted ?? -.infinity) >= (autoDischarge ? 10 : 30) {
            gaugingCheckStarted = now
            Task { @MainActor [weak self, battery = services.battery] in
                let limit = await battery.gaugingLimit()
                guard let self, self.gaugingCheckStarted == now else { return }
                let updated = BatteryGauging(reading: limit)
                if self.systemGauging != updated {
                    self.systemGauging = updated
                    self.observeBatteryLimit(self.services.battery.snapshot())
                }
            }
        }

        if let upper = batteryLimitObservation.target, autoDischarge, batteryProtection, !calibrationMode,
           chargeEnforcementAvailable, !batteryPolicyNeedsUpdate, !batteryHelperUpdateInProgress {
            let request = dischargeCycle.request(gauging: systemGauging, level: battery.level, upper: upper,
                                                 pluggedIn: battery.adapterPresent, valid: battery.hasChargingTelemetry,
                                                 full: battery.fullyCharged, charging: battery.isCharging,
                                                 current: battery.currentMilliAmps, now: now)
            renewDischarge(active: request)
        } else {
            renewDischarge(active: false)
        }
        let previous = batteryLimitObservation.state
        batteryLimitObservation.observe(level: battery.level, connected: battery.externalConnected,
            charging: battery.isCharging, current: battery.currentMilliAmps,
            valid: battery.hasChargingTelemetry, now: now, gaugingLimit: dischargeRequested ? nil : systemGauging.target)
        if previous != .delayed, batteryLimitObservation.state == .delayed,
           let message = batteryLimitObservation.message {
            recordNotification(message, kind: .warning)
        }
    }

    func restoreCharging(reportResult: Bool = true) {
        services.battery.restore { [weak self] success, message in
            guard reportResult else { return }
            Task { @MainActor in
                self?.systemMessage = success ? message : "충전 제어 복구 실패: \(message)"
            }
        }
    }
}
