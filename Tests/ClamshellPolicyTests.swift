import Foundation
import IOKit
import IOKit.pwr_mgt

// Run with swiftc BetterMacBatteryHelper/{BatteryPolicy,SMCController}.swift
// Tests/ClamshellPolicyTests.swift -o /tmp/bettermac-clamshell-tests
@main struct ClamshellPolicyTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var checks = 0
        func test(_ name: String, _ body: () throws -> Void) rethrows {
            try body(); checks += 1; print("PASS: \(name)")
        }
        func expectFailure(_ body: () throws -> Void) {
            do { try body(); fatalError("Expected failure") } catch {}
        }
        try test("renew, replace an expired charge hold once and forget a timed-out hold on OFF") {
            var created: IOPMAssertionID = 0
            var expired = false
            var released: [IOPMAssertionID] = []
            let hold = TimedPowerAssertion(type: "ChargeInhibit", name: "test", calls: .init(
                create: { properties, id in
                    let values = properties as NSDictionary
                    precondition(values[kIOPMAssertionTimeoutKey] as? Int == 60)
                    precondition(values[kIOPMAssertionTimeoutActionKey] as? String == kIOPMAssertionTimeoutActionRelease)
                    created += 1
                    id = created
                    expired = false
                    return kIOReturnSuccess
                },
                renew: { id, timeout in
                    precondition(id == created && (timeout as NSNumber).intValue == 60)
                    return expired ? kIOReturnBadArgument : kIOReturnSuccess
                },
                release: { id in
                    released.append(id)
                    return expired ? kIOReturnBadArgument : kIOReturnSuccess
                },
                exists: { _ in !expired }
            ))
            try hold.setHeld(true)
            try hold.setHeld(true)
            precondition(created == 1 && released.isEmpty)
            expired = true
            try hold.setHeld(true)
            try hold.setHeld(true)
            precondition(created == 2 && released == [1])
            expired = true
            try hold.setHeld(false)
            try hold.setHeld(false)
            precondition(created == 2 && released == [1, 2])
        }
        try test("retain live IDs on release errors and retry a rejected replacement without reusing the stale ID") {
            var attempts = 0
            var live = true
            var result = kIOReturnBadArgument
            var released: [IOPMAssertionID] = []
            let hold = TimedPowerAssertion(type: "ChargeInhibit", name: "test", calls: .init(
                create: { _, id in
                    attempts += 1
                    if attempts == 2 { return kIOReturnNotPrivileged }
                    id = IOPMAssertionID(attempts)
                    return kIOReturnSuccess
                },
                renew: { _, _ in kIOReturnBadArgument },
                release: { released.append($0); return result },
                exists: { _ in live }
            ))
            try hold.setHeld(true)
            expectFailure { try hold.setHeld(true) }
            live = false
            result = kIOReturnNotPrivileged
            expectFailure { try hold.setHeld(false) }
            precondition(attempts == 1 && released == [1, 1])
            result = kIOReturnNotFound
            expectFailure { try hold.setHeld(true) }
            try hold.setHeld(true)
            result = kIOReturnSuccess
            try hold.setHeld(false)
            precondition(attempts == 3 && released == [1, 1, 1, 3])
        }
        try test("legacy policy migrates with clamshell discharge OFF") {
            let json = #"{"enabled":true,"upperLimit":75,"lowerLimit":70,"temperatureLimit":35,"autoDischarge":false,"calibrationMode":false}"#
            let policy = try JSONDecoder().decode(BatteryPolicy.self, from: Data(json.utf8))
            precondition(policy.clamshellDischarge != true && policy.isValid)
            var invalid = policy
            invalid.lowerLimit = invalid.upperLimit
            precondition(!invalid.isValid)
            invalid = policy
            invalid.temperatureLimit = .nan
            precondition(!invalid.isValid)
            expectFailure { try BatteryPolicyController.shared.update(invalid) }
        }
        test("lid gate, explicit opt-in, unknown lid and stop request") {
            var policy = BatteryPolicy()
            precondition(policy.allowsDischarge(requested: true, lidClosed: false))
            precondition(!policy.allowsDischarge(requested: true, lidClosed: true))
            precondition(!policy.allowsDischarge(requested: true, lidClosed: nil))
            var permit = DischargePermit()
            let now = ContinuousClock.now
            permit.renew(active: true, externalDisplay: true, now: now)
            precondition(!permit.allows(policy, lidClosed: true, now: now))
            policy.clamshellDischarge = true
            precondition(policy.allowsDischarge(requested: true, lidClosed: true))
            precondition(!permit.allows(policy, lidClosed: nil, now: now))
            precondition(permit.allows(policy, lidClosed: true, now: now.advanced(by: .seconds(14))))
            precondition(!permit.allows(policy, lidClosed: true, now: now.advanced(by: .seconds(15))))
            permit.renew(active: true, externalDisplay: false, now: now)
            precondition(!permit.allows(policy, lidClosed: true, now: now))
            precondition(permit.allows(policy, lidClosed: false, now: now))
            permit.renew(active: false, externalDisplay: true, now: now)
            precondition(!permit.allows(policy, lidClosed: false, now: now))
            precondition(!policy.allowsDischarge(requested: false, lidClosed: true))
        }
        try test("timer renews, expires after a stalled client, and respects shorter remaining time") {
            var value = false
            var writes: [Bool] = []
            let protection = ClosedLidProtection(ClamshellSleepLease(url: directory.appendingPathComponent("time"), read: { value }, write: { value = $0; writes.append(value) }))
            let id = UUID(), start = ContinuousClock.now
            try protection.renewTimer(for: id, seconds: 3600, now: start)
            try protection.renewTimer(for: id, seconds: 3600, now: start + .seconds(5))
            try protection.expireTimers(now: start + .seconds(16))
            precondition(value && writes == [true])
            try protection.expireTimers(now: start + .seconds(20))
            precondition(!value)
            try protection.renewTimer(for: id, seconds: 2, now: start + .seconds(22))
            try protection.expireTimers(now: start + .seconds(24))
            precondition(!value && writes == [true, false, true, false])
        }
        test("manual sleep cancels inflow cut, ignores late renewals and requires a fresh wake request") {
            let policy = BatteryPolicy(enabled: true, upperLimit: 65, lowerLimit: 60, autoDischarge: true,
                                       clamshellDischarge: true, sailingMode: true)
            var session = DischargeSession()
            func allowed(_ level: Int) -> Bool {
                session.allowsCut(requested: policy.requestsAdapterCut(level: level), policy: policy,
                                  lidClosed: true, observingPower: true)
            }
            precondition(session.renew(active: true, externalDisplay: true) && allowed(79))
            session.willSleep(lidClosed: true, reason: "Software Sleep", cuttingInput: true)
            precondition(!session.renew(active: true, externalDisplay: true) && !allowed(79))
            precondition(policy.sailingHold(level: 79, wasHolding: false))
            session.didWake()
            precondition(!allowed(79))
            precondition(session.renew(active: true, externalDisplay: true) && allowed(79))
            precondition(!allowed(65) && policy.sailingHold(level: 65, wasHolding: true))
        }
        test("lid-triggered sleep during a cut cannot repeat on wake until the lid opens") {
            let policy = BatteryPolicy(enabled: true, autoDischarge: true, clamshellDischarge: true)
            var session = DischargeSession()
            func allowed(_ lid: Bool?, observing: Bool = true) -> Bool {
                session.allowsCut(requested: true, policy: policy, lidClosed: lid, observingPower: observing)
            }
            precondition(session.renew(active: true, externalDisplay: true))
            precondition(!allowed(true, observing: false) && allowed(true))
            session.willSleep(lidClosed: true, reason: "Clamshell Sleep", cuttingInput: true)
            session.didWake()
            precondition(session.renew(active: true, externalDisplay: true))
            precondition(!allowed(true) && !allowed(nil) && allowed(false) && allowed(true))
            session.willSleep(lidClosed: nil, reason: nil, cuttingInput: true)
            precondition(session.waitingForOpenLid)
        }
        test("calibration cannot bypass sleep or missing power notifications") {
            let policy = BatteryPolicy(enabled: true, calibrationMode: true, clamshellDischarge: true)
            var session = DischargeSession()
            session.willSleep(lidClosed: false, reason: "Software Sleep", cuttingInput: true)
            precondition(!session.allowsCut(requested: true, policy: policy, lidClosed: false, observingPower: true))
            session.didWake()
            precondition(!session.allowsCut(requested: true, policy: policy, lidClosed: false, observingPower: false))
            precondition(session.allowsCut(requested: true, policy: policy, lidClosed: false, observingPower: true))
        }
        try test("disconnect only cancels the matching client and shutdown drops all timers") {
            var value = false
            let protection = ClosedLidProtection(ClamshellSleepLease(url: directory.appendingPathComponent("clients"), read: { value }, write: { value = $0 }))
            let old = UUID(), current = UUID()
            try protection.renewTimer(for: old, seconds: 15)
            try protection.renewTimer(for: current, seconds: 15)
            try protection.disconnect(old)
            precondition(value)
            try protection.disconnect(current)
            precondition(!value)
            try protection.renewTimer(for: current, seconds: 15)
            protection.clearTimers()
            try protection.expireTimers()
            precondition(!value)
        }
        try test("reject invalid durations and unverified holds, then restore a pre-existing hold") {
            var value = false
            let url = directory.appendingPathComponent("readback")
            let protection = ClosedLidProtection(ClamshellSleepLease(url: url, read: { value }, write: { _ in }))
            let id = UUID()
            for duration in [Double.nan, .infinity, -1, 10] {
                expectFailure { try protection.renewTimer(for: id, seconds: duration) }
                precondition(!FileManager.default.fileExists(atPath: url.path))
            }
            value = true
            try protection.renewTimer(for: id, seconds: 15)
            try protection.disconnect(id)
            precondition(value && !FileManager.default.fileExists(atPath: url.path))
        }
        try test("lease restores original setting and is idempotent") {
            var value = false
            var writes: [Bool] = []
            let lease = ClamshellSleepLease(url: directory.appendingPathComponent("normal"), read: { value }, write: { value = $0; writes.append($0) })
            try lease.acquire(); try lease.acquire()
            precondition(value)
            try lease.release(); try lease.release()
            precondition(!value && writes == [true, false])
        }
        try test("pre-existing sleep inhibition is preserved") {
            let lease = ClamshellSleepLease(url: directory.appendingPathComponent("existing"), read: { true }, write: { _ in fatalError("Must not modify existing setting") })
            try lease.acquire(); try lease.release()
        }
        try test("restart recovers journal without in-memory state") {
            var value = false
            let url = directory.appendingPathComponent("restart")
            try ClamshellSleepLease(url: url, read: { value }, write: { value = $0 }).acquire()
            precondition(value)
            try ClamshellSleepLease(url: url, read: { value }, write: { value = $0 }).release()
            precondition(!value && !FileManager.default.fileExists(atPath: url.path))
        }
        try test("failed acquisition is not accepted and can be recovered") {
            let url = directory.appendingPathComponent("rejected")
            let lease = ClamshellSleepLease(url: url, read: { false }, write: { _ in })
            expectFailure { try lease.acquire() }
            try lease.release()
            precondition(!FileManager.default.fileExists(atPath: url.path))
        }
        try test("failed restoration retains journal for retry") {
            var value = false
            var reject = false
            let url = directory.appendingPathComponent("retry")
            let lease = ClamshellSleepLease(url: url, read: { value }, write: {
                if reject { throw ClamshellSleepLease.failure("Injected failure") }
                value = $0
            })
            try lease.acquire(); reject = true
            expectFailure { try lease.release() }
            precondition(FileManager.default.fileExists(atPath: url.path))
            reject = false; try lease.release(); precondition(!value)
        }
        try test("external removal of inhibition invalidates active lease") {
            var value = false
            let lease = ClamshellSleepLease(url: directory.appendingPathComponent("external"), read: { value }, write: { value = $0 })
            try lease.acquire(); value = false
            expectFailure { try lease.acquire() }
            try lease.release()
        }
        test("adapter cut requires explicit opt-in and stops at target") {
            var policy = BatteryPolicy(enabled: true, upperLimit: 70, lowerLimit: 65)
            precondition(!policy.requestsAdapterCut(level: 75))
            policy.autoDischarge = true
            precondition(policy.requestsAdapterCut(level: 75))
            precondition(!policy.requestsAdapterCut(level: 70))
            precondition(!policy.requestsAdapterCut(level: 65))
            policy.upperLimit = 65
            policy.lowerLimit = 60
            policy.sailingMode = true
            for closed in [true, false] {
                precondition(policy.allowsDischarge(requested: policy.requestsAdapterCut(level: 66), lidClosed: closed) == !closed)
                precondition(!policy.allowsDischarge(requested: policy.requestsAdapterCut(level: 65), lidClosed: closed))
                precondition(policy.sailingHold(level: 65, wasHolding: false))
            }
            policy.enabled = false
            precondition(!policy.requestsAdapterCut(level: 75))
        }
        test("legacy charge hysteresis and thermal cutoff including disabled protection") {
            var policy = BatteryPolicy(enabled: true, upperLimit: 70, lowerLimit: 65, temperatureLimit: 35)
            precondition(policy.chargingDecision(level: 65, temperature: 30, wasCharging: false))
            precondition(policy.chargingDecision(level: 67, temperature: 30, wasCharging: true))
            precondition(!policy.chargingDecision(level: 70, temperature: 30, wasCharging: true))
            precondition(!policy.chargingDecision(level: 67, temperature: 30, wasCharging: false))
            precondition(!policy.chargingDecision(level: 10, temperature: 35, wasCharging: true))
            precondition(policy.chargingDecision(level: 65, temperature: 34, wasCharging: false))
            policy.temperatureLimit = 0
            precondition(policy.chargingDecision(level: 65, temperature: 46, wasCharging: false))
            policy.temperatureLimit = 35
            precondition(policy.thermalHoldDecision(temperature: 36, wasHolding: false))
            policy.autoDischarge = true
            precondition(policy.thermalHoldDecision(temperature: 35, wasHolding: false))
            precondition(policy.thermalHoldDecision(temperature: 34, wasHolding: true))
            precondition(!policy.thermalHoldDecision(temperature: 33, wasHolding: true))
            policy.temperatureLimit = 0
            precondition(!policy.thermalHoldDecision(temperature: 40, wasHolding: true))
            policy.sailingMode = true
            precondition(policy.sailingHold(level: 70, wasHolding: false))
            precondition(policy.sailingHold(level: 67, wasHolding: true))
            precondition(!policy.sailingHold(level: 65, wasHolding: true))
            precondition(!policy.sailingHold(level: 67, wasHolding: false))
            policy.sailingMode = false
            precondition(!policy.sailingHold(level: 70, wasHolding: true))
            policy.sailingMode = true
            policy.temperatureLimit = 35
            policy.autoDischarge = false
            let hotAtLower = policy.thermalHoldDecision(temperature: 36, wasHolding: false)
                || policy.sailingHold(level: 65, wasHolding: true)
            let coolAtUpper = policy.thermalHoldDecision(temperature: 33, wasHolding: true)
                || policy.sailingHold(level: 70, wasHolding: false)
            let coolAtLower = policy.thermalHoldDecision(temperature: 33, wasHolding: true)
                || policy.sailingHold(level: 65, wasHolding: true)
            precondition(hotAtLower && coolAtUpper && !coolAtLower)
            precondition(!policy.requestsAdapterCut(level: 75))
        }
        print("\(checks) tests passed; no hardware or power preferences changed.")
    }
}
