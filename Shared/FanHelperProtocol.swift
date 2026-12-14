import Foundation

let fanHelperMachService = "com.bettermac.fan-helper-v11"

struct ThermalSensorReading: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let value: Double
}

struct FanReading: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let currentRPM: Int
    let minimumRPM: Int
    let maximumRPM: Int
    let controllable: Bool
}

struct ThermalSnapshot: Codable {
    let sensors: [ThermalSensorReading]
    let fans: [FanReading]
    let fanDiagnostic: String?
    let helperSessionID: String?

    init(sensors: [ThermalSensorReading], fans: [FanReading], fanDiagnostic: String? = nil, helperSessionID: String? = nil) {
        self.sensors = sensors
        self.fans = fans
        self.fanDiagnostic = fanDiagnostic
        self.helperSessionID = helperSessionID
    }
}

@objc protocol FanHelperProtocol {
    func applyFanControls(_ data: Data, reply: @escaping (Bool, String) -> Void)
    func snapshot(reply: @escaping (Data?, String?) -> Void)
    func setFanControl(index: Int, automatic: Bool, targetRPM: Int, reply: @escaping (Bool, String) -> Void)
    func restoreAutomatic(reply: @escaping (Bool, String) -> Void)
}

struct FanControlRequest: Codable {
    let index: Int
    let automatic: Bool
    let targetRPM: Int
}

final class FanRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false

    func tryAcquire() -> Bool {
        guard lock.try() else { return false }
        defer { lock.unlock() }
        guard !busy else { return false }
        busy = true
        return true
    }

    func release() {
        lock.lock()
        busy = false
        lock.unlock()
    }
}

enum FanAutomaticRecovery {
    // Mode 3 is a documented M4 firmware-owned state after yielding Ftst.
    // Unknown modes and missing readbacks are not evidence of restoration.
    static func isAutomatic(ownership: Double, modes: [Double]) -> Bool {
        ownership == 0 && !modes.isEmpty && modes.allSatisfy { $0 == 0 || $0 == 3 }
    }

    struct Outcome {
        var attemptFailures: [String] = []
        var verificationFailures: [String] = []
    }

    // Operations must honor their deadline. Synchronous driver calls cannot be
    // interrupted here; the budget bounds retries, not a blocked kernel call.
    static func run(count: Int, deadline: TimeInterval,
                    now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                    reset: (Int, TimeInterval) throws -> Void,
                    release: (TimeInterval) throws -> Void,
                    verifyOwnership: () throws -> Void,
                    verifyFan: (Int) throws -> Void) -> Outcome {
        var outcome = Outcome()
        let resetDeadline = max(now(), deadline - 5)
        for index in 0..<count {
            let start = now()
            let share = max(0, resetDeadline - start) / Double(count - index)
            do { try reset(index, min(deadline, start + share)) }
            catch { outcome.attemptFailures.append("팬 \(index + 1) 복구 시도: \(error.localizedDescription)") }
        }
        do { try release(deadline) }
        catch { outcome.attemptFailures.append("Ftst 해제 시도: \(error.localizedDescription)") }
        do { try verifyOwnership() }
        catch { outcome.verificationFailures.append("Ftst 최종 확인: \(error.localizedDescription)") }
        for index in 0..<count {
            do { try verifyFan(index) }
            catch { outcome.verificationFailures.append("팬 \(index + 1) 최종 확인: \(error.localizedDescription)") }
        }
        return outcome
    }
}

enum FanControlWait {
    static func until(deadline: TimeInterval,
                      now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                      sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
                      operation: () throws -> Bool) throws {
        repeat {
            if try operation() { return }
            let remaining = deadline - now()
            guard remaining > 0 else { break }
            sleep(min(0.1, remaining))
        } while now() <= deadline
        throw NSError(domain: "BetterMacFanControl", code: 408,
                      userInfo: [NSLocalizedDescriptionKey: "팬 제어 전환 확인 시간이 초과되었습니다."])
    }
}
