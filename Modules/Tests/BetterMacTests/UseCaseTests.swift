import BetterMacApplication
import BetterMacDomain
import XCTest

private final class Controls: ChargeControlPort, FanControlPort {
    var native: [Int] = []
    var nativeError: String?
    var policies: [ChargePolicy] = []
    var batches: [[FanCommand]] = []
    var restored = false
    func setNativeLimit(_ limit: Int) -> String? { native.append(limit); return nativeError }
    func submit(_ policy: ChargePolicy, completion: @escaping (Bool, String) -> Void) {
        policies.append(policy)
        completion(true, "accepted")
    }
    func submit(_ commands: [FanCommand], completion: @escaping (Bool, String) -> Void) {
        batches.append(commands)
        completion(true, "accepted")
    }
    func restore(completion: @escaping (Bool, String) -> Void) {
        restored = true
        completion(true, "restored")
    }
}

private final class Registry: HelperRegistry {
    var legacy: Set<HelperKind> = []
    var states: [HelperKind: HelperState] = [:]
    var rejected: HelperKind?
    var events: [String] = []
    func verify(_ helper: HelperKind) throws {
        if rejected == helper { throw CocoaError(.fileReadNoPermission) }
    }
    func isLegacy(_ helper: HelperKind) -> Bool { legacy.contains(helper) }
    func removeLegacy(_ helpers: [HelperKind], handingOff: Bool) throws {
        events.append(helpers.map(\.title).joined())
        legacy.subtract(helpers)
    }
    func unregister(_ helper: HelperKind) async throws {
        events.append("unregister")
        states[helper] = .notInstalled
    }
    func register(_ helper: HelperKind) throws {
        events.append("register")
        states[helper] = .requiresApproval
    }
    func bundledState(of helper: HelperKind) -> HelperState { states[helper] ?? .notInstalled }
    func needsUpdate(_ helper: HelperKind) -> Bool { false }
}

final class UseCaseTests: XCTestCase {
    func testChargeRoutingAndFailedNativeWrite() {
        let controls = Controls()
        let apply = ApplyChargePolicy(port: controls)
        func policy(_ limit: Double, native: Bool = true, calibration: Bool = false) -> ChargePolicy {
            ChargePolicy(limit: limit, protection: true, allowBelow80: true, nativeAvailable: native,
                         thermalProtection: false, temperature: 40, sailing: true, sailingRange: 10,
                         discharge: true, clamshell: true, calibration: calibration)
        }
        var results: [ApplyChargePolicy.Outcome] = []
        apply.execute(policy(65)) { results.append($0) }
        apply.execute(policy(90, native: false)) { results.append($0) }
        XCTAssertEqual(controls.native, [])
        XCTAssertEqual(controls.policies.map(\.lower), [55, 80])
        controls.nativeError = "PowerUI"
        apply.execute(policy(85)) { results.append($0) }
        XCTAssertEqual(controls.native, [85])
        XCTAssertEqual(controls.policies.map(\.upper), [65, 90, 85])
        XCTAssertEqual(results, [.submitted("accepted"), .submitted("accepted"), .nativeFailure("PowerUI")])
        XCTAssertFalse(policy(65, calibration: true).autoDischarge)
    }

    func testFanBoundsAndDuplicateRejection() {
        let controls = Controls()
        let fans = ControlFans(port: controls)
        let high = FanCommand(index: 0, automatic: false, rpm: 8000, minimum: 1200, maximum: 5000)
        let half = FanCommand(index: 1, ratio: 0.5, minimum: 1500, maximum: 5200)
        fans.apply([high, high]) { success, _ in XCTAssertFalse(success) }
        fans.apply([high, half]) { success, _ in XCTAssertTrue(success) }
        XCTAssertEqual(controls.batches.map { $0.map(\.targetRPM) }, [[5000, 3350]])
        fans.restore { success, _ in XCTAssertTrue(success) }
        XCTAssertTrue(controls.restored)
    }

    func testHelperPreflightMigrationAndRemoval() async throws {
        let registry = Registry()
        let manage = ManageHelpers(registry: registry)
        let targets = HelperKind.allCases
        registry.legacy = Set(targets)
        registry.rejected = .fan
        do {
            try await manage.execute(targets, action: .setup)
            XCTFail("Unsigned daemon should block the entire batch")
        } catch { XCTAssertTrue(registry.events.isEmpty) }
        registry.rejected = nil
        let ready = try await manage.prepare(targets)
        XCTAssertFalse(ready)
        registry.states[.battery] = .enabled
        do {
            try await manage.execute(targets, action: .setup)
            XCTFail("One service is still waiting for approval")
        } catch {
            XCTAssertEqual(registry.events, ["register", "register"])
            XCTAssertEqual(registry.legacy, Set(targets))
        }
        registry.states[.fan] = .enabled
        try await manage.execute(targets, action: .setup)
        XCTAssertEqual(registry.events, ["register", "register", "팬배터리"])
        XCTAssertTrue(registry.legacy.isEmpty)
        try await manage.execute(targets, action: .remove)
        XCTAssertEqual(registry.events.suffix(2), ["unregister", "unregister"])
        XCTAssertFalse(HelperKind.fan.canAutoUpdate(installed: 12, offered: 13, legacy: true))
        XCTAssertFalse(HelperKind.battery.canAutoUpdate(installed: nil, offered: 8, legacy: true))
        XCTAssertTrue(HelperKind.fan.canAutoUpdate(installed: 13, offered: 14, legacy: true))
    }
}
