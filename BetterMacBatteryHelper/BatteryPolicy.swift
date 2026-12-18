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

final class TimedPowerAssertion {
    let type: String
    let name: String

    init(type: String, name: String) {
        self.type = type
        self.name = name
    }
    private var assertion: IOPMAssertionID?

    func setHeld(_ held: Bool) throws {
        if !held {
            if let id = assertion {
                let result = IOPMAssertionRelease(id)
                guard result == kIOReturnSuccess || result == kIOReturnNotFound else {
                    throw ClamshellSleepLease.failure("전원 요청 해제 실패: \(result)")
                }
                assertion = nil
            }
            return
        }
        if let id = assertion {
            let result = IOPMAssertionSetProperty(id, kIOPMAssertionTimeoutKey as CFString, 60 as CFNumber)
            if result == kIOReturnSuccess { return }
            try setHeld(false)
        }
        let properties: [String: Any] = [
            kIOPMAssertionTypeKey: type,
            kIOPMAssertionNameKey: name,
            kIOPMAssertionLevelKey: kIOPMAssertionLevelOn,
            kIOPMAssertionTimeoutKey: 60,
            kIOPMAssertionTimeoutActionKey: kIOPMAssertionTimeoutActionRelease
        ]
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithProperties(properties as CFDictionary, &id)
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
    private let displayHold = TimedPowerAssertion(type: kIOPMAssertionTypePreventUserIdleDisplaySleep as String,
                                                  name: "BetterMac external display during discharge")
    private var permit = DischargePermit()
    private var notificationPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0

    func start() {
        load()
        // Restore a lease left by an interrupted helper before applying policy.
        do { try setDischarging(false) }
        catch { statusMessage = "클램쉘 복구 실패: \(error.localizedDescription)" }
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
        // A failed SMC write must not strand an expired timer-only hold.
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { return }
        do { try sleepProtection.expireTimers() }
        catch { NSLog("BetterMacBatteryHelper lid timer expiry: %@", error.localizedDescription) }
        do { try apply() }
        catch { NSLog("BetterMacBatteryHelper policy error: %@", error.localizedDescription) }
    }

    func renewLidTimer(for id: UUID, seconds: Double) throws {
        policyLock.lock()
        defer { policyLock.unlock() }
        guard !stopping else { throw ClamshellSleepLease.failure("헬퍼 종료 중입니다.") }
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
        let changed = permit.valid() != enabled || permit.externalDisplay != (enabled && externalDisplay)
        permit.renew(active: enabled, externalDisplay: externalDisplay)
        if changed { try apply() }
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
            permit = DischargePermit()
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
            permit = DischargePermit()
            var failureMessage = "클램쉘/충전 제어 오류: \(error.localizedDescription)"
            // Release the discharge hold without cancelling an independent timer.
            // If adapter recovery fails, retain the journal for the next retry.
            do { try setDischarging(false) }
            catch { failureMessage += " · 복구 대기: \(error.localizedDescription)" }
            do { try chargeHold.setHeld(false) }
            catch { failureMessage += " · 전원 요청 해제 실패: \(error.localizedDescription)" }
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
        let closed = lid != false
        let allowed = enabled && (policy.calibrationMode
            ? policy.allowsDischarge(requested: true, lidClosed: lid)
            : permit.allows(policy, lidClosed: lid))
        // Arm before cutting inflow. Waiting for the lid notification alone can lose
        // the race with sleep when the lid closes during an existing discharge.
        let protect = allowed && policy.clamshellDischarge == true &&
            (policy.calibrationMode ? closed : permit.externalDisplay)
        if protect {
            try displayHold.setHeld(true)
            try sleepProtection.setDischarge(true)
        }
        if SMCController.usesGoldenGateRange {
            try SMCController.setTahoeDischarging(enabled: allowed)
        } else {
            try SMCController.setForceDischarging(enabled: allowed)
        }
        if !protect {
            try sleepProtection.setDischarge(false)
            try displayHold.setHeld(false)
        }
        if allowed && SMCController.usesGoldenGateRange {
            statusMessage = protect ? "어댑터 차단 확인 · 외장 화면 잠자기 방지 중" : "강제 방전 중 · 어댑터 차단 확인"
        } else if enabled && closed && !allowed {
            statusMessage = "클램쉘 방전 대기 · 어댑터 전원 유지"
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

// Serialized by policyLock. The adapter and each XPC client own independent
// holds on one journal. Every policy pass checks the timer deadlines.
final class ClosedLidProtection {
    private let lease: ClamshellSleepLease
    private var discharge = false
    private var timers: [UUID: ContinuousClock.Instant] = [:]

    init(_ lease: ClamshellSleepLease = ClamshellSleepLease()) { self.lease = lease }

    func setDischarge(_ active: Bool) throws {
        if active { try lease.acquire() }
        discharge = active
        if !discharge { try expireTimers() }
    }

    func expireTimers(now: ContinuousClock.Instant = .now) throws {
        timers = timers.filter { $0.value > now }
        if !discharge && timers.isEmpty { try lease.release() }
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
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return (IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.boolValue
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
