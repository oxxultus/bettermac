import WidgetKit

extension AppModel {
    private var widgetFans: WidgetState.Fans {
        func empty(_ text: String) -> WidgetState.Fans { .init(speeds: [], status: text) }
        if unsupportedFeatures.contains(.turbine) { return empty("팬 없는 모델") }
        if !isFeatureEnabled(.turbine) { return empty("팬 기능 꺼짐") }
        if fanHelperUpdateAvailable { return empty("헬퍼 업데이트 필요") }
        if fanHelperState != .enabled { return empty("헬퍼 설치 필요") }
        guard fanHelperResponsive, !fans.isEmpty else { return empty("센서 응답 대기") }
        let mode = fanCurveEnabled ? "온도별 제어" : fanManualModes.values.contains(true) ? "수동 제어" : "자동 제어"
        return .init(speeds: fans.map(\.currentRPM), status: fans.contains(where: \.controllable) ? mode : "읽기 전용")
    }

    func publishWidgetState(force: Bool = false) {
        let timer: WidgetState.Timer = !isFeatureEnabled(.caffeine) ? .disabled
            : preventSleep ? .running(until: preventSleepUntil) : .idle
        let battery = isFeatureEnabled(.battery) && batteryPowerState != .unknown
            ? WidgetState.Battery(level: batteryLevel, status: batteryPowerState,
                                  limit: batteryProtection ? Int(chargeLimit.rounded()) : nil,
                                  temperature: batteryTemperature.map { Int($0.rounded()) }) : nil
        let note = unsupportedFeatures.contains(.battery) ? "내장 배터리 없음"
            : isFeatureEnabled(.battery) ? "측정 대기" : "배터리 기능 꺼짐"
        let state = WidgetState(timer: timer, battery: battery, batteryNote: note, fans: widgetFans, updated: .now)
        let reload = force || state.shouldReload(after: lastWidgetState, lastReload: lastWidgetReload)
        // Snapshot the existing monitor; don't spend WidgetKit's update budget on every RPM change.
        guard reload || state.updated.timeIntervalSince(lastWidgetState?.updated ?? .distantPast) >= 30 else { return }
        do {
            try WidgetState.save(state)
            lastWidgetState = state
            if reload {
                lastWidgetReload = state.updated
                WidgetCenter.shared.reloadAllTimelines()
            }
        } catch {
            if force { NSLog("BetterMac widget container unavailable: %@", error.localizedDescription) }
        }
    }

    func performWidgetAction(_ action: WidgetAction) throws {
        guard !needsSetup else { throw WidgetControl.ControlError.unavailable }
        if action == .refresh {
            widgetFanRefreshPending = fanHelperState == .enabled && isFeatureEnabled(.turbine)
            refresh(refreshDisplays: false)
            if widgetFanRefreshPending { refreshThermals() }
            publishWidgetState(force: true)
            return
        }
        guard isFeatureEnabled(.caffeine) else { throw WidgetControl.ControlError.unavailable }
        if action == .stop {
            stopPreventSleep()
        } else if !preventSleep {
            startPreventSleep(minutes: action == .halfHour ? 30 : 60)
        }
        guard preventSleep == (action != .stop) else { throw WidgetControl.ControlError.failed }
    }
}
