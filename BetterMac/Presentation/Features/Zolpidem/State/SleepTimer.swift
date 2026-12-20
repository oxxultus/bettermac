import SwiftUI

enum SleepPreventionDuration: Int, CaseIterable, Identifiable {
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120
    case fourHours = 240
    case eightHours = 480
    case twelveHours = 720

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .fifteenMinutes: "15분"
        case .thirtyMinutes: "30분"
        case .oneHour: "1시간"
        case .twoHours: "2시간"
        case .fourHours: "4시간"
        case .eightHours: "8시간"
        case .twelveHours: "12시간"
        }
    }
}

extension AppModel {
    var lidTimerSupported: Bool { batteryHelperState == .enabled && batteryHelperRevision >= 8 }
    var preventSleepStatus: String {
        guard preventSleep else { return "꺼짐" }
        guard let preventSleepUntil else { return "항상 켜짐" }
        return "\(preventSleepUntil.formatted(date: .omitted, time: .shortened))까지"
    }

    func setPreventSleep(_ value: Bool) {
        value ? startPreventSleep(minutes: nil) : stopPreventSleep()
    }

    func startPreventSleep(minutes: Int?) {
        startPreventSleep(until: minutes.map { Date().addingTimeInterval(Double($0 * 60)) }, startedAt: .now)
    }

    func syncLidTimer() {
        let remaining = preventSleepUntil?.timeIntervalSinceNow ?? 15
        let requested = isFeatureEnabled(.caffeine) && preventSleep && preventSleepWithLidClosed && remaining > 0
        guard requested || lidTimerRequested else { return }
        guard MacHardware.current.hasInternalBattery, lidTimerSupported, !batteryHelperUpdateInProgress else {
            lidTimerGeneration += 1
            lidTimerInFlight = false
            if !lidTimerMessage.isEmpty { lidTimerMessage = "" }
            return
        }

        // A slow reply must still reach the UI. A stop or restart always takes priority.
        guard !lidTimerInFlight || requested != lidTimerRequested else { return }
        lidTimerInFlight = true
        lidTimerGeneration += 1
        let generation = lidTimerGeneration
        if requested != lidTimerRequested {
            lidTimerMessage = requested ? "덮개 잠자기 방지 확인 중…" : "덮개 잠자기 방지 해제 중…"
        }
        lidTimerRequested = requested
        services.battery.renewLidTimer(seconds: requested ? min(remaining, 15) : 0) { [weak self] ok, detail in
            Task { @MainActor in
                guard let self, self.lidTimerGeneration == generation else { return }
                self.lidTimerInFlight = false
                let message: String
                if ok {
                    message = requested ? "덮개를 닫아도 잠자기 방지 중" : ""
                } else {
                    self.lidTimerRequested = true // Retry a failed release on the next poll.
                    message = (requested ? "덮개 잠자기 방지 미확인 · " : "해제 미확인 · ") + detail
                }
                if self.lidTimerMessage != message { self.lidTimerMessage = message }
            }
        }
    }

    func startPreventSleep(until end: Date?, startedAt: Date) {
        guard isFeatureEnabled(.caffeine) else { return }
        defer { syncLidTimer(); publishWidgetState() }
        do {
            try MacSleep.setPreventSleep(true)
        } catch {
            preventSleep = false
            preventSleepUntil = nil
            systemMessage = error.localizedDescription
            return
        }
        preventSleepTask?.cancel()
        preventSleep = true
        preventSleepUntil = end
        preventSleepStartedAt = startedAt
        UserDefaults.standard.set(startedAt, forKey: "PreventSleepStartedAt")
        UserDefaults.standard.set(end == nil, forKey: "PreventSleepAlways")
        if let end { UserDefaults.standard.set(end, forKey: "PreventSleepUntil") }
        else { UserDefaults.standard.removeObject(forKey: "PreventSleepUntil") }
        guard let end else { return }
        preventSleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.stopPreventSleep()
        }
    }

    func stopPreventSleep() {
        defer { syncLidTimer(); publishWidgetState() }
        preventSleepTask?.cancel()
        preventSleepTask = nil
        preventSleep = false
        preventSleepUntil = nil
        preventSleepStartedAt = nil
        UserDefaults.standard.set(false, forKey: "PreventSleepAlways")
        UserDefaults.standard.removeObject(forKey: "PreventSleepUntil")
        UserDefaults.standard.removeObject(forKey: "PreventSleepStartedAt")
        do { try MacSleep.setPreventSleep(false) }
        catch { systemMessage = error.localizedDescription }
    }
}
