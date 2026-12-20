import SwiftUI
import BetterMacDomain

extension AppModel {
    var fanControlsBusy: Bool { fanFeatureTransitioning || fanPresetInFlight || fanWritesInFlight > 0 || fanHelperUpdateInProgress }
    var hasPersistedFanControl: Bool { UserDefaults.standard.object(forKey: "FanManualModes") != nil }

    func restoreSavedFanSettings(completion: @escaping (Bool, String) -> Void) {
        guard fans.contains(where: \.controllable) else {
            completion(false, "제어 가능한 팬이 감지되지 않았습니다.")
            return
        }
        if fans.allSatisfy({ fanManualModes[$0.id] != true }), !fanCurveEnabled {
            services.fans.restore(completion: completion)
            return
        }
        let targets = fans.filter(\.controllable).map { fan in
            FanCommand(index: fan.id, automatic: fanManualModes[fan.id] != true,
                              rpm: Int(fanTargets[fan.id] ?? Double(fan.minimumRPM)),
                       minimum: fan.minimumRPM, maximum: fan.maximumRPM)
        }
        services.fans.apply(targets, completion: completion)
    }

    func setFanAutomatic(_ fan: FanReading) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight,
              fanWritesInFlight == 0, !fanHelperUpdateInProgress, !fanHelperUpdateAvailable, fan.controllable else { return }
        fanWritesInFlight += 1
        let command = FanCommand(index: fan.id, automatic: true, rpm: fan.currentRPM, minimum: fan.minimumRPM, maximum: fan.maximumRPM)
        services.fans.apply([command]) { [weak self] success, message in
            Task { @MainActor in
                self?.fanWritesInFlight -= 1
                if success {
                    self?.fanManualModes[fan.id] = false
                    self?.fanAppliedTargets.removeValue(forKey: fan.id)
                    self?.refreshThermals()
                }
                else { self?.fanAppliedTargets.removeAll(); self?.systemMessage = message }
            }
        }
    }

    func setFanTarget(_ fan: FanReading, rpm: Double) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight,
              fanWritesInFlight == 0, !fanHelperUpdateInProgress, !fanHelperUpdateAvailable, fan.controllable else { return }
        fanWritesInFlight += 1
        let safeRPM = Int(min(max(rpm, Double(fan.minimumRPM)), Double(fan.maximumRPM)))
        fanTargets[fan.id] = Double(safeRPM)
        let command = FanCommand(index: fan.id, automatic: false, rpm: safeRPM, minimum: fan.minimumRPM, maximum: fan.maximumRPM)
        services.fans.apply([command]) { [weak self] success, message in
            Task { @MainActor in
                self?.fanWritesInFlight -= 1
                if success {
                    self?.fanManualModes[fan.id] = true
                    self?.fanAppliedTargets[fan.id] = Double(safeRPM)
                    self?.refreshThermals()
                } else { self?.fanAppliedTargets.removeAll() }
                self?.systemMessage = success ? "\(fan.name) \(safeRPM) RPM 적용" : message
            }
        }
    }

    func setAllFansAutomatic() {
        applyFanPreset(ratio: nil, notifyOnSuccess: false) { _ in }
    }

    func setAllFans(ratio: Double) {
        applyFanPreset(ratio: ratio) { _ in }
    }

    func applyFanTargets(_ targets: [Int: Int], notifyOnSuccess: Bool = true, completion: @escaping (Bool) -> Void) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight, fanWritesInFlight == 0,
              !fanHelperUpdateInProgress, !fanHelperUpdateAvailable else { completion(false); return }
        let targetFans = fans.filter { $0.controllable && targets[$0.id] != nil }
        guard !targetFans.isEmpty else { completion(false); return }
        let requests = targetFans.map { fan in
            let requested = targets[fan.id] ?? fan.currentRPM
            return FanCommand(index: fan.id, automatic: false, rpm: requested, minimum: fan.minimumRPM, maximum: fan.maximumRPM)
        }
        sendFanBatch(requests, notifyOnSuccess: notifyOnSuccess, completion: completion)
    }

    func applyFanPreset(ratio: Double?, notifyOnSuccess: Bool = true, completion: @escaping (Bool) -> Void) {
        guard fanFeatureRequested, !fanFeatureTransitioning, fanWritesInFlight == 0,
              !fanHelperUpdateInProgress, !fanHelperUpdateAvailable else { completion(false); return }
        if fanPresetInFlight {
            pendingFanPreset?.completion(false)
            pendingFanPreset = (ratio, notifyOnSuccess, completion)
            return
        }
        startFanPreset(ratio: ratio, notifyOnSuccess: notifyOnSuccess, completion: completion)
    }

    private func startFanPreset(ratio: Double?, notifyOnSuccess: Bool, completion: @escaping (Bool) -> Void) {
        let targets = fans.filter(\.controllable)
        guard !targets.isEmpty else { completion(false); return }
        fanPresetInFlight = true
        if ratio == nil {
            services.fans.restore { [weak self] success, message in
                Task { @MainActor in
                    guard let self else { completion(false); return }
                    if success {
                        for fan in targets { self.fanManualModes[fan.id] = false }
                    }
                    self.fanAppliedTargets.removeAll()
                    if !success || notifyOnSuccess { self.recordNotification(message, kind: success ? .success : .error) }
                    self.fanPresetInFlight = false
                    completion(success)
                    if let pending = self.pendingFanPreset {
                        self.pendingFanPreset = nil
                        self.startFanPreset(ratio: pending.ratio, notifyOnSuccess: pending.notifyOnSuccess, completion: pending.completion)
                    } else { self.refreshThermals() }
                }
            }
            return
        }
        let requests = targets.map { fan in
            FanCommand(index: fan.id, ratio: ratio ?? 0, minimum: fan.minimumRPM, maximum: fan.maximumRPM)
        }
        sendFanBatch(requests, notifyOnSuccess: notifyOnSuccess, completion: completion)
    }

    private func sendFanBatch(_ requests: [FanCommand], notifyOnSuccess: Bool, completion: @escaping (Bool) -> Void) {
        fanPresetInFlight = true
        refreshFanMonitorBurst(seconds: 35)
        services.fans.apply(requests) { [weak self] success, message in
            Task { @MainActor in
                guard let self else { completion(false); return }
                if success {
                    for request in requests {
                        self.fanManualModes[request.index] = !request.automatic
                        self.fanTargets[request.index] = Double(request.targetRPM)
                        self.fanAppliedTargets[request.index] = request.automatic ? nil : Double(request.targetRPM)
                    }
                } else { self.fanAppliedTargets.removeAll() }
                if !success || notifyOnSuccess { self.recordNotification(message, kind: success ? .success : .error) }
                self.fanPresetInFlight = false
                self.refreshFanMonitorBurst(seconds: 8)
                completion(success)
                if let pending = self.pendingFanPreset {
                    self.pendingFanPreset = nil
                    self.startFanPreset(ratio: pending.ratio, notifyOnSuccess: pending.notifyOnSuccess, completion: pending.completion)
                } else { self.refreshThermals() }
            }
        }
    }
}
