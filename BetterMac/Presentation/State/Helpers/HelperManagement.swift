import SwiftUI
import BetterMacDomain

extension AppModel {
    var helperBusy: Bool {
        helperBatchStage != nil || batteryFeatureTransitioning || batteryHelperUpdateInProgress
            || fanControlsBusy || removingFanHelper || AppUpdates.shared.busy
    }

    var supportedHelpers: [HelperKind] {
        HelperKind.allCases.filter { !unsupportedFeatures.contains($0 == .battery ? .battery : .turbine) }
    }

    func helperState(_ helper: HelperKind) -> HelperState {
        helper == .battery ? batteryHelperState : fanHelperState
    }

    var needsApproval: Bool { supportedHelpers.contains { helperState($0) == .requiresApproval } }
    var helpersNeedUpdate: Bool { batteryHelperUpdateAvailable || fanHelperUpdateAvailable }
    var helpersNeedAttention: Bool {
        needsApproval || helpersNeedUpdate || supportedHelpers.contains {
            let requested = $0 == .battery ? batteryFeatureRequested : fanFeatureRequested
            let responsive = $0 == .battery ? batteryHelperResponsive : fanHelperResponsive
            return requested && (helperState($0) != .enabled || !responsive)
        }
    }
    var helperStatusSymbol: String { helpersNeedAttention ? "exclamationmark.circle" : "checkmark.shield" }
    var helperSummary: String {
        if helperBatchStage != nil { return "헬퍼 관리 중" }
        if needsApproval { return "헬퍼 승인 필요" }
        if helpersNeedUpdate { return "헬퍼 업데이트" }
        if helpersNeedAttention { return "헬퍼 확인" }
        let connected = supportedHelpers.filter {
            helperState($0) == .enabled && ($0 == .battery ? batteryHelperResponsive : fanHelperResponsive)
        }
        return connected.isEmpty ? "헬퍼 관리" : connected.map(\.title).joined(separator: " · ") + " 연결됨"
    }

    func manageHelpers(_ action: HelperAction, automatic: Bool = false) {
        guard services.environment.canManage, !helperBusy, displayPreview == nil, !changingDisplayProfile else { return }
        let registry = services.environment
        let defaults = UserDefaults.standard
        let initialKey = "HelperSetupOfferedV1"
        let first = !defaults.bool(forKey: initialKey)
            && HelperKind.allCases.allSatisfy { registry.state(of: $0) == .notInstalled }
        if automatic { defaults.set(true, forKey: initialKey) }
        let targets = HelperKind.allCases.filter { helper in
            let state = registry.state(of: helper)
            let plan = HelperPlan(supported: supportedHelpers.contains(helper),
                                  requested: helper == .battery ? batteryFeatureRequested || preventSleepWithLidClosed : fanFeatureRequested,
                                  installed: state == .enabled, pendingApproval: state == .requiresApproval,
                                  legacy: registry.isLegacy(helper), outdated: automatic ? registry.canAutoUpdate(helper) : registry.needsUpdate(helper))
            return plan.includes(action, firstLaunch: first, automatic: automatic)
        }
        guard !targets.isEmpty || action == .remove else {
            if !automatic { systemMessage = needsApproval ? "시스템 설정에서 BetterMac을 승인하세요." : "설치할 헬퍼가 없습니다." }
            return
        }
        let battery = targets.contains(.battery)
        let fan = targets.contains(.fan)
        if battery && batteryHelperState == .enabled && (dischargeRequested || calibrationMode || (preventSleep && preventSleepWithLidClosed && action != .remove)) {
            systemMessage = "방전·교정·덮개 보호가 끝난 뒤 설정에서 다시 시도하세요."
            return
        }
        helperBatchStage = "시스템 제어 상태 확인 중"
        batteryHelperUpdateInProgress = battery
        fanHelperUpdateInProgress = fan
        if battery { batteryProbeGeneration += 1; batteryPolicyApplyTask?.cancel() }
        if fan { fanLifecycleGeneration += 1 }
        Task {
            defer {
                if fan {
                    services.fan.resetConnection()
                    fanAppliedTargets.removeAll()
                    restoredFanControlAfterLaunch = false
                    fanHelperResponsive = false
                }
                if battery {
                    services.battery.resetConnection()
                    batteryHelperResponsive = false
                    batteryHelperControlAvailable = false
                }
                batteryHelperUpdateInProgress = false
                fanHelperUpdateInProgress = false
                helperBatchStage = nil
                refresh(refreshDisplays: false)
                if battery { probeBatteryHelper(synchronizeOnSuccess: true); syncLidTimer() }
            }
            do {
                if fan && fanHelperState == .enabled {
                    helperBatchStage = "팬 자동 제어 복구 중"
                    for _ in 0..<50 where fanSnapshotInFlight { try await Task.sleep(for: .milliseconds(200)) }
                    guard !fanSnapshotInFlight else { throw ServiceError("팬 센서 조회가 끝나지 않아 중단했습니다.") }
                    let result: (Bool, String) = await withCheckedContinuation { continuation in
                        services.fans.restore { continuation.resume(returning: ($0, $1)) }
                    }
                    guard result.0 else { throw ServiceError("팬 자동 제어 복구 실패 · " + result.1) }
                    try await Task.sleep(for: .seconds(3))
                }
                if action == .remove && preventSleep {
                    stopPreventSleep()
                    services.battery.resetConnection()
                }
                if battery && batteryHelperState == .enabled && action != .setup {
                    helperBatchStage = "기본 충전 상태 복구 중"
                    guard !nativeChargeLimitAvailable || services.battery.setNativeLimit(100) == nil else {
                        throw ServiceError("충전 제한을 해제하지 못했습니다.")
                    }
                    let result: (Bool, String) = await withCheckedContinuation { continuation in
                        services.battery.restore { continuation.resume(returning: ($0, $1)) }
                    }
                    guard result.0 else { throw ServiceError("충전 제어 복구 실패 · " + result.1) }
                    if nativeChargeLimitAvailable {
                        try await Task.sleep(for: .seconds(12))
                        let (currentLimit, error) = services.battery.currentNativeLimit()
                        guard currentLimit == 100, error == nil else {
                            throw ServiceError("macOS 기본 충전 설정을 확인할 수 없습니다.")
                        }
                    }
                }
                helperBatchStage = action == .remove ? "헬퍼 등록 해제 중" : "헬퍼 등록 및 승인 확인 중"
                try await services.helpers.execute(targets, action: action)
                if action == .remove {
                    guard HelperKind.allCases.allSatisfy({ registry.state(of: $0) == .notInstalled }) else {
                        throw ServiceError("남아 있는 헬퍼를 확인한 뒤 다시 시도하세요.")
                    }
                    if MacLogin.launchesAtLogin { try MacLogin.setLaunchAtLogin(false) }
                    try services.environment.trashVerifiedApplication()
                    helperBatchStage = nil
                    NSApp.terminate(nil)
                } else {
                    let waiting = targets.contains { registry.state(of: $0) == .requiresApproval }
                    systemMessage = waiting ? "로그인 항목 및 확장 프로그램에서 BetterMac을 승인하세요." : "헬퍼 등록 후 연결 확인 중"
                    if waiting { services.environment.openApprovalSettings() }
                }
            } catch {
                systemMessage = Self.maintenanceError(error, action: "헬퍼 관리") + " · 설정에서 등록 상태를 확인하세요."
            }
        }
    }
}
