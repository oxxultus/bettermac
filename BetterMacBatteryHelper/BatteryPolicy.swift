import Foundation
import IOKit
import IOKit.pwr_mgt

struct BatteryPolicy: Codable {
    var enabled = false
    var upperLimit = 65
    var lowerLimit = 55
    var temperatureLimit = 35.0
    var autoDischarge = false
    var calibrationMode = false
    // Optional for migration of existing policy files; missing means OFF.
    var clamshellDischarge: Bool? = false
    var sailingMode: Bool? = false

    var isValid: Bool {
        (30...100).contains(upperLimit) && (20..<upperLimit).contains(lowerLimit)
            && (temperatureLimit == 0 || (35...45).contains(temperatureLimit))
    }

    func sailingHold(level: Int, wasHolding: Bool) -> Bool {
        guard enabled, sailingMode == true else { return false }
        if level <= lowerLimit { return false }
        if level >= upperLimit { return true }
        return wasHolding
    }

    func allowsDischarge(requested: Bool, lidClosed: Bool?) -> Bool {
        requested && (lidClosed == false || (lidClosed == true && clamshellDischarge == true))
    }

    func requestsAdapterCut(level: Int) -> Bool {
        enabled && autoDischarge && level > upperLimit
    }

    func chargingDecision(level: Int, temperature: Double, wasCharging: Bool) -> Bool {
        if temperatureLimit > 0 && temperature >= temperatureLimit { return false }
        if level >= upperLimit { return false }
        if level <= lowerLimit { return true }
        return wasCharging
    }

    func thermalHoldDecision(temperature: Double, wasHolding: Bool) -> Bool {
        guard enabled, temperatureLimit > 0 else { return false }
        return wasHolding ? temperature > temperatureLimit - 2 : temperature >= temperatureLimit
    }
}

// Never persist permission to interrupt adapter power. A stored preference alone
// cannot prove that a display is still attached or that the app is still running.
struct DischargePermit {
    private var deadline: ContinuousClock.Instant?
    private(set) var externalDisplay = false

    mutating func renew(active: Bool, externalDisplay: Bool, now: ContinuousClock.Instant = .now) {
        deadline = active ? now.advanced(by: .seconds(15)) : nil
        self.externalDisplay = active && externalDisplay
    }

    func valid(at now: ContinuousClock.Instant = .now) -> Bool {
        guard let deadline else { return false }
        return now < deadline
    }

    func allows(_ policy: BatteryPolicy, lidClosed: Bool?, now: ContinuousClock.Instant = .now) -> Bool {
        guard valid(at: now), let lidClosed else { return false }
        return !lidClosed || (externalDisplay && policy.clamshellDischarge == true)
    }
}

// A wake never inherits the previous permission to interrupt adapter power.
struct DischargeSession {
    private(set) var sleeping = false
    private(set) var waitingForOpenLid = false
    private var permit = DischargePermit()

    mutating func renew(active: Bool, externalDisplay: Bool) -> Bool {
        let enabled = active && !sleeping
        let changed = permit.valid() != enabled || permit.externalDisplay != (enabled && externalDisplay)
        permit.renew(active: enabled, externalDisplay: externalDisplay)
        return changed
    }

    mutating func revoke() { permit = DischargePermit() }

    mutating func willSleep(lidClosed: Bool?, reason: String?, cuttingInput: Bool) {
        sleeping = true
        revoke()
        // A lid-induced sleep during discharge must not loop on the next wake.
        if cuttingInput && lidClosed != false && (reason == "Clamshell Sleep" || reason == nil) {
            waitingForOpenLid = true
        }
    }

    mutating func didWake() { sleeping = false }

    mutating func allowsCut(requested: Bool, policy: BatteryPolicy, lidClosed: Bool?, observingPower: Bool) -> Bool {
        guard !sleeping, observingPower else { return false }
        if lidClosed == false { waitingForOpenLid = false }
        guard requested, !waitingForOpenLid else { return false }
        if policy.calibrationMode { return policy.allowsDischarge(requested: true, lidClosed: lidClosed) }
        return permit.allows(policy, lidClosed: lidClosed)
    }
}

final class TimedPowerAssertion {
    struct Calls {
        let create: (CFDictionary, inout IOPMAssertionID) -> IOReturn
        let renew: (IOPMAssertionID, CFNumber) -> IOReturn
        let release: (IOPMAssertionID) -> IOReturn
        let exists: (IOPMAssertionID) -> Bool

        static let system = Calls(
            create: { IOPMAssertionCreateWithProperties($0, &$1) },
            renew: { IOPMAssertionSetProperty($0, kIOPMAssertionTimeoutKey as CFString, $1) },
            release: IOPMAssertionRelease,
            exists: { IOPMAssertionCopyProperties($0)?.takeRetainedValue() != nil }
        )
    }

    struct ReleaseFailure: LocalizedError {
        let result: IOReturn
        var errorDescription: String? { "전원 요청 해제 실패: \(result)" }
    }

    private let type: String
    private let name: String
    private let calls: Calls
    private let timeout = 60
    private var assertion: IOPMAssertionID?

    init(type: String, name: String, calls: Calls = .system) {
        self.type = type
        self.name = name
        self.calls = calls
    }

    func setHeld(_ held: Bool) throws {
        if let id = assertion {
            if held && calls.renew(id, timeout as CFNumber) == kIOReturnSuccess { return }
            let result = calls.release(id)
            // TimeoutActionRelease can retire the ID while the helper is asleep.
            // Keep ownership on a real release failure so the next tick can retry.
            let expired = result == kIOReturnBadArgument && !calls.exists(id)
            guard result == kIOReturnSuccess || result == kIOReturnNotFound || expired else {
                throw ReleaseFailure(result: result)
            }
            assertion = nil
        }
        guard held else { return }

        let properties: [String: Any] = [
            kIOPMAssertionTypeKey: type,
            kIOPMAssertionNameKey: name,
            kIOPMAssertionLevelKey: kIOPMAssertionLevelOn,
            kIOPMAssertionTimeoutKey: timeout,
            kIOPMAssertionTimeoutActionKey: kIOPMAssertionTimeoutActionRelease
        ]
        var id: IOPMAssertionID = 0
        let result = calls.create(properties as CFDictionary, &id)
        guard result == kIOReturnSuccess else {
            throw ClamshellSleepLease.failure("전원 요청 실패: \(result)")
        }
        assertion = id
    }
}

final class BatteryPolicyController {
    static let shared = BatteryPolicyController()
    private let policyURL = URL(fileURLWithPath: "/Library/Application Support/BetterMac/battery-policy.json")
    private var policy = BatteryPolicy()
    private var stopping = false
    private var timer: DispatchSourceTimer?
    private enum CalibrationPhase { case chargingToFull, discharging, recharging, holding }
    private var calibrationPhase: CalibrationPhase?
    private var holdStartedAt: Date?
    private let policyLock = NSRecursiveLock()
    private let sleepProtection = ClosedLidProtection()
    private var statusMessage = "연결됨"
    private var legacyChargingAllowed = false
    private var thermalHolding = false
    private var sailingHolding = true
    private let chargeHold = TimedPowerAssertion(type: "ChargeInhibit", name: "BetterMac charging hysteresis")
    private var session = DischargeSession()
    private var adapterCutPending = false
    private var powerConnection: io_connect_t = 0
    private var powerNotification: io_object_t = 0
    private var powerPort: IONotificationPortRef?
    private var notificationPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0

    func start() {
        load()
        // Restore a lease left by an interrupted helper before applying policy.
        do { try setDischarging(false) }
        catch { statusMessage = "클램쉘 복구 실패: \(error.localizedDescription)" }
        observePower()
        observeLid()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: 5)
        timer.setEventHandler { [weak self] in
            self?.reapply()
        }
        timer.resume()
        self.timer = timer
    }

    func runtimeMessage() -> String {
        policyLock.lock()
        defer { policyLock.unlock() }
        return statusMessage
    }

    func prepareToStop() throws {
        policyLock.lock()
        defer { policyLock.unlock() }
        stopping = true
        timer?.cancel()
        sleepProtection.clearTimers()
        let discharge = Result { try setDischarging(false) }
        try chargeHold.setHeld(false)
        try discharge.get()
    }

    // The singleton and these registrations live for the lifetime of the daemon.
    private func observePower() {
        powerConnection = IORegisterForSystemPower(Unmanaged.passUnretained(self).toOpaque(), &powerPort, {
            context, _, message, argument in
            guard let context else { return }
            let controller = Unmanaged<BatteryPolicyController>.fromOpaque(context).takeUnretainedValue()
            // IOMessage.h iokit_common_msg macros aren't imported by Swift.
            let common: UInt32 = 0x38 << 26
            switch message {
            case common | 0x270, common | 0x280: // CanSystemSleep, SystemWillSleep
                defer { IOAllowPowerChange(controller.powerConnection, Int(bitPattern: argument)) }
                if message == (common | 0x280) { controller.willSleep() }
            case common | 0x300: // SystemHasPoweredOn
                controller.didWake()
            default: break
            }
        }, &powerNotification)
        guard powerConnection != 0, let powerPort else {
            NSLog("BetterMacBatteryHelper: power notifications unavailable, adapter cut disabled")
            return
        }
        IONotificationPortSetDispatchQueue(powerPort, DispatchQueue(label: "com.bettermac.battery.power", qos: .userInitiated))
    }

    private func willSleep() {
        policyLock.lock()
        defer { policyLock.unlock() }
        session.willSleep(lidClosed: ClamshellSleepLease.rootBool("AppleClamshellState"),
                          reason: ClamshellSleepLease.rootProperty("Last Sleep Reason") as? String,
                          cuttingInput: adapterCutPending)
        guard adapterCutPending else { return }
        do { try setDischarging(false) }
        catch {
            statusMessage = "잠자기 전 어댑터 복구 미확인 · \(error.localizedDescription)"
            NSLog("BetterMacBatteryHelper: %@", statusMessage)
        }
    }

    private func didWake() {
        policyLock.lock()
        defer { policyLock.unlock() }
        session.didWake()
        reapply()
    }

    private func observeLid() {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        defer { IOObjectRelease(root) }
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, .global(qos: .userInitiated))
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { context, _, message, _ in
            // IOPM.h macro is not imported by Swift: iokit_family_msg(13, 0x100).
            let clamshellMessage: UInt32 = (0x38 << 26) | (13 << 14) | 0x100
            guard message == clamshellMessage, let context else { return }
            Unmanaged<BatteryPolicyController>.fromOpaque(context).takeUnretainedValue().reapply()
        }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
    }

    private func reapply() {
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping, !session.sleeping else { return }
        do { try sleepProtection.expireTimers() }
        catch { NSLog("BetterMacBatteryHelper lid timer expiry: %@", error.localizedDescription) }
        do { try apply() }
        catch { NSLog("BetterMacBatteryHelper policy error: %@", error.localizedDescription) }
    }

    func renewLidTimer(for id: UUID, seconds: Double) throws {
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { throw ClamshellSleepLease.failure("헬퍼 종료 중입니다.") }
        guard !session.sleeping || seconds == 0 else { throw ClamshellSleepLease.failure("잠자기 전환 중입니다.") }
        try sleepProtection.renewTimer(for: id, seconds: seconds)
    }

    func cancelLidTimer(for id: UUID) {
        policyLock.lock()
        defer { policyLock.unlock() }
        do { try sleepProtection.disconnect(id) }
        catch { NSLog("BetterMacBatteryHelper lid timer recovery: %@", error.localizedDescription) }
    }

    func renewDischarge(active: Bool, externalDisplay: Bool) throws -> String {
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { throw ClamshellSleepLease.failure("헬퍼 종료 중입니다.") }
        let enabled = active && policy.enabled && policy.autoDischarge && !policy.calibrationMode
        if session.renew(active: enabled, externalDisplay: externalDisplay) { try apply() }
        return statusMessage
    }

    func currentPolicy() -> BatteryPolicy {
        policyLock.lock()
        defer { policyLock.unlock() }
        return policy
    }

    func update(_ policy: BatteryPolicy, restoring: Bool = false) throws {
        guard policy.isValid else { throw ClamshellSleepLease.failure("안전 범위를 벗어난 설정입니다.") }
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { throw ClamshellSleepLease.failure("헬퍼 종료 중입니다.") }
        let previous = (self.policy, calibrationPhase, holdStartedAt, legacyChargingAllowed, thermalHolding, sailingHolding)
        if policy.enabled && policy.sailingMode == true && (!self.policy.enabled || self.policy.sailingMode != true) {
            sailingHolding = true
        }
        let shouldStopForcedDischarge = self.policy.enabled && self.policy.autoDischarge
            && (!policy.enabled || !policy.autoDischarge)
        if policy.calibrationMode, !self.policy.calibrationMode { calibrationPhase = .chargingToFull }
        if !policy.calibrationMode { calibrationPhase = nil; holdStartedAt = nil }
        if !policy.enabled || !policy.autoDischarge || policy.calibrationMode || policy.upperLimit != self.policy.upperLimit {
            session.revoke()
        }
        self.policy = policy
        do {
            if shouldStopForcedDischarge { try setDischarging(false) }
            try apply()
            if restoring && SMCController.usesGoldenGateRange { try SMCController.resetGoldenGateRange() }
            try persistPolicy()
        } catch {
            (self.policy, calibrationPhase, holdStartedAt, legacyChargingAllowed, thermalHolding, sailingHolding) = previous
            let failure = error
            do { try apply() }
            catch {
                throw ClamshellSleepLease.failure("\(failure.localizedDescription) · 이전 설정 복구 대기: \(error.localizedDescription)")
            }
            throw failure
        }
    }

    func restore() throws {
        policyLock.lock()
        defer { policyLock.unlock() }
        var disabled = policy
        disabled.enabled = false
        disabled.calibrationMode = false
        try update(disabled, restoring: true)
    }

    private func load() {
        guard let data = try? Data(contentsOf: policyURL), let saved = try? JSONDecoder().decode(BatteryPolicy.self, from: data), saved.isValid else { return }
        policy = saved
    }

    private func apply() throws {
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { return }
        do { try applyCurrentPolicy() }
        catch {
            session.revoke()
            var failureMessage = "클램쉘/충전 제어 오류: \(error.localizedDescription)"
            do { try setDischarging(false) }
            catch { failureMessage += " · 복구 대기: \(error.localizedDescription)" }
            if !(error is TimedPowerAssertion.ReleaseFailure) {
                do { try chargeHold.setHeld(false) }
                catch { failureMessage += " · \(error.localizedDescription)" }
            }
            statusMessage = failureMessage
            throw error
        }
    }

    private func applyCurrentPolicy() throws {
        guard policy.enabled else {
            thermalHolding = false
            sailingHolding = false
            try chargeHold.setHeld(false)
            try setDischarging(false)
            if !SMCController.usesGoldenGateRange { try SMCController.setCharging(enabled: true) }
            statusMessage = "연결됨"
            return
        }
        guard let state = batteryState() else {
            try setDischarging(false)
            throw ClamshellSleepLease.failure("배터리 상태를 읽지 못해 강제 방전을 중단했습니다.")
        }
        let closed = ClamshellSleepLease.rootBool("AppleClamshellState") ?? true
        if policy.calibrationMode {
            try chargeHold.setHeld(false)
            sailingHolding = false
            if closed && policy.clamshellDischarge != true {
                try setDischarging(false)
                try SMCController.setCharging(enabled: false)
                statusMessage = "클램쉘 보호 · 교정 대기 · 어댑터 사용 유지"
                return
            }
            try applyCalibration(level: state.level)
            return
        }
        // Sub-80 limits use the preferences backend; PowerUI's allowed-values
        // list and removed CHTE keys do not describe this backend's capability.
        if SMCController.usesGoldenGateRange {
            if policy.upperLimit < 80 {
                try SMCController.setPreferencesChargeLimit(enabled: true, limit: policy.upperLimit)
            }
            let hold = policy.sailingHold(level: state.level, wasHolding: sailingHolding)
            let thermalHold = policy.thermalHoldDecision(temperature: state.temperature, wasHolding: thermalHolding)
            try chargeHold.setHeld(hold || thermalHold)
            sailingHolding = hold
            thermalHolding = thermalHold
            // Temperature protection never cuts inflow or acquires a sleep lease.
            try setDischarging(policy.requestsAdapterCut(level: state.level))
            if thermalHold && !statusMessage.contains("어댑터 차단 확인") {
                statusMessage = "온도 보호 · 충전 보류 요청됨 · 2°C 하강 후 온도 보류 해제"
                    + (hold ? " · 충전 반복 방지도 보류 중" : "")
                return
            }
            if closed && policy.clamshellDischarge != true && policy.requestsAdapterCut(level: state.level) {
                statusMessage = "클램쉘 보호 · 어댑터 차단 대기 · 충전 상한 유지"
            } else if hold && !policy.requestsAdapterCut(level: state.level) {
                statusMessage = "충전 반복 방지 · 충전 보류 요청됨 · \(policy.lowerLimit)% 이하에서 해제 · 실측 검증 중"
            }
            return
        }
        let charging = policy.chargingDecision(level: state.level, temperature: state.temperature,
                                               wasCharging: legacyChargingAllowed)
        try SMCController.setCharging(enabled: charging)
        legacyChargingAllowed = charging
        let tooHot = policy.temperatureLimit > 0 && state.temperature >= policy.temperatureLimit
        try setDischarging(!tooHot && policy.requestsAdapterCut(level: state.level))
    }

    private func setDischarging(_ enabled: Bool) throws {
        let lid = ClamshellSleepLease.rootBool("AppleClamshellState")
        let observing = powerConnection != 0 && powerPort != nil
        let allowed = session.allowsCut(requested: enabled, policy: policy, lidClosed: lid,
            observingPower: observing)
        if allowed { adapterCutPending = true }
        if SMCController.usesGoldenGateRange {
            try SMCController.setTahoeDischarging(enabled: allowed)
        } else {
            try SMCController.setForceDischarging(enabled: allowed)
        }
        adapterCutPending = allowed
        if !allowed && !session.sleeping { try sleepProtection.expireTimers() }
        if enabled && !observing {
            statusMessage = "잠자기 알림을 받을 수 없어 자동 방전 대기 중"
        } else if allowed && SMCController.usesGoldenGateRange {
            statusMessage = "강제 방전 중 · 어댑터 차단 확인"
        } else if enabled && lid != false && !allowed {
            statusMessage = session.waitingForOpenLid
                ? "클램쉘 방전 일시 중지 · 덮개를 열면 다시 확인합니다."
                : "클램쉘 방전 대기 · 어댑터 전원 유지"
        } else {
            statusMessage = "연결됨"
        }
    }

    private func persistPolicy() throws {
        try FileManager.default.createDirectory(at: policyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(policy).write(to: policyURL, options: .atomic)
    }

    private func applyCalibration(level: Int) throws {
        if SMCController.usesGoldenGateRange {
            switch calibrationPhase ?? .chargingToFull {
            case .chargingToFull:
                try setDischarging(false)
                try SMCController.setTahoeCharging(enabled: true)
                if level >= 100 { calibrationPhase = .discharging }
            case .discharging:
                try SMCController.setTahoeCharging(enabled: false)
                try setDischarging(true)
                if level <= 15 { calibrationPhase = .recharging }
            case .recharging:
                try setDischarging(false)
                try SMCController.setTahoeCharging(enabled: true)
                if level >= 100 { holdStartedAt = .now; calibrationPhase = .holding }
            case .holding:
                try setDischarging(false)
                try SMCController.setTahoeCharging(enabled: true)
                if let holdStartedAt, Date().timeIntervalSince(holdStartedAt) >= 3600 {
                    policy.calibrationMode = false
                    calibrationPhase = nil
                    self.holdStartedAt = nil
                    try persistPolicy()
                }
            }
            return
        }
        switch calibrationPhase ?? .chargingToFull {
        case .chargingToFull:
            try setDischarging(false)
            try SMCController.setCharging(enabled: true)
            if level >= 100 { calibrationPhase = .discharging }
        case .discharging:
            try SMCController.setCharging(enabled: false)
            try setDischarging(true)
            if level <= 15 { calibrationPhase = .recharging }
        case .recharging:
            try setDischarging(false)
            try SMCController.setCharging(enabled: true)
            if level >= 100 {
                holdStartedAt = .now
                calibrationPhase = .holding
            }
        case .holding:
            try setDischarging(false)
            try SMCController.setCharging(enabled: true)
            if let holdStartedAt, Date().timeIntervalSince(holdStartedAt) >= 3600 {
                policy.calibrationMode = false
                calibrationPhase = nil
                self.holdStartedAt = nil
                try persistPolicy()
            }
        }
    }

    private func batteryState() -> (level: Int, temperature: Double)? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any],
              let level = (properties["CurrentCapacity"] as? NSNumber)?.intValue, (0...100).contains(level) else { return nil }
        guard let rawTemperature = batteryTemperature(service: service) else { return nil }
        return (level, Double(rawTemperature) / 100)
    }

    private func batteryTemperature(service: io_registry_entry_t) -> Int? {
        if let value = temperature(in: registryProperties(service)) { return value }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(
            service,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &iterator
        ) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            if let value = temperature(in: registryProperties(child)) { return value }
        }
        return nil
    }

    private func registryProperties(_ service: io_registry_entry_t) -> [String: Any] {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == kIOReturnSuccess else { return [:] }
        return unmanaged?.takeRetainedValue() as? [String: Any] ?? [:]
    }

    private func temperature(in properties: [String: Any]) -> Int? {
        if let value = (properties["Temperature"] as? NSNumber)?.intValue, value > 0 { return value }
        if let value = (properties["VirtualTemperature"] as? NSNumber)?.intValue, value > 0 { return value }
        guard let batteryData = properties["BatteryData"] as? [String: Any] else { return nil }
        return (batteryData["Temperature"] as? NSNumber)?.intValue
            ?? (batteryData["VirtualTemperature"] as? NSNumber)?.intValue
    }
}

// Only an explicit closed-lid timer may acquire the system-wide sleep override.
// Expiry also recovers journals left behind by older helpers.
final class ClosedLidProtection {
    private let lease: ClamshellSleepLease
    private var timers: [UUID: ContinuousClock.Instant] = [:]

    init(_ lease: ClamshellSleepLease = ClamshellSleepLease()) { self.lease = lease }

    func expireTimers(now: ContinuousClock.Instant = .now) throws {
        timers = timers.filter { $0.value > now }
        if timers.isEmpty { try lease.release() }
    }

    func renewTimer(for id: UUID, seconds: Double, now: ContinuousClock.Instant = .now) throws {
        guard seconds.isFinite, seconds >= 0 else { throw ClamshellSleepLease.failure("잘못된 타이머 시간입니다.") }
        if seconds == 0 {
            timers[id] = nil
            try expireTimers(now: now)
            return
        }
        do {
            try lease.acquire()
            timers[id] = now.advanced(by: .seconds(min(15, seconds)))
        } catch {
            timers[id] = nil
            try expireTimers(now: now)
            throw error
        }
    }

    func disconnect(_ id: UUID) throws {
        guard timers[id] != nil else { return }
        try renewTimer(for: id, seconds: 0)
    }

    func clearTimers() { timers.removeAll() }
}

// A journaled lease, not a permanent power preference. The helper owns only its
// change to SleepDisabled; Zolpidem's independent IOPM assertions are untouched.
final class ClamshellSleepLease {
    private struct Journal: Codable { let original: Bool }
    private let url: URL
    private let read: () throws -> Bool
    private let write: (Bool) throws -> Void
    private var active = false

    init(
        url: URL = URL(fileURLWithPath: "/Library/Application Support/BetterMac/clamshell-sleep-lease.json"),
        read: @escaping () throws -> Bool = {
            guard let value = rootBool("SleepDisabled") else {
                throw failure("잠자기 상태를 확인하지 못했습니다.")
            }
            return value
        },
        write: @escaping (Bool) throws -> Void = { try setSleepDisabled($0) }
    ) {
        self.url = url
        self.read = read
        self.write = write
    }

    func acquire() throws {
        if active {
            guard try read() else { throw Self.failure("시스템 잠자기 방지가 해제되었습니다.") }
            return
        }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw Self.failure("이전 잠자기 설정 복구가 필요합니다.")
        }
        let original = try read()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Journal(original: original)).write(to: url, options: .atomic)
        if !original { try write(true) }
        guard try read() else { throw Self.failure("시스템 잠자기 방지 적용을 확인하지 못했습니다.") }
        active = true
    }

    func release() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { active = false; return }
        let journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: url))
        if !journal.original {
            if try read() { try write(false) }
            guard try !read() else { throw Self.failure("원래 잠자기 설정 복구를 확인하지 못했습니다.") }
        }
        try FileManager.default.removeItem(at: url)
        active = false
    }

    static func rootBool(_ key: String) -> Bool? {
        (rootProperty(key) as? NSNumber)?.boolValue
    }

    static func rootProperty(_ key: String) -> AnyObject? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "BetterMacClamshell", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func setSleepDisabled(_ disabled: Bool) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-a", "disablesleep", disabled ? "1" : "0"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        guard done.wait(timeout: .now() + 3) == .success else {
            process.terminate()
            throw failure("잠자기 설정 명령 시간이 초과되었습니다.")
        }
        guard process.terminationStatus == 0 else { throw failure("잠자기 설정을 변경하지 못했습니다.") }
    }
}
