import Foundation

@main struct FanControlWaitTests {
    static func main() throws {
        precondition(FanSMCValue.decode(type: "flt ", bytes: [0]) == nil)
        precondition(FanSMCValue.decode(type: "flt ", bytes: [0, 0, 192, 127]) == nil)
        precondition(FanSMCValue.decode(type: "ui32", bytes: [1, 0, 0]) == nil)
        precondition(FanSMCValue.decode(type: "sp78", bytes: [255, 128]) == -0.5)
        precondition(FanSMCValue.decode(type: "fpe2", bytes: [31, 64]) == 2000)
        var clock = 0.0
        var sleeps = 0
        try FanControlWait.until(deadline: 1, now: { clock }, sleep: { clock += $0; sleeps += 1 }) { true }
        precondition(sleeps == 0, "Warm path must not sleep")

        var attempts = 0
        try FanControlWait.until(deadline: 1, now: { clock }, sleep: { clock += $0 }) {
            attempts += 1
            return attempts == 4
        }
        precondition(attempts == 4 && clock < 0.31, "Poll eventual readback, without fixed delay")

        clock = 0
        do {
            try FanControlWait.until(deadline: 0.25, now: { clock }, sleep: { clock += $0 }) { false }
            preconditionFailure("Missing timeout")
        } catch { precondition(clock == 0.25) }

        clock = 0
        do {
            try FanControlWait.until(deadline: 1, now: { clock }, sleep: { clock += $0 }) {
                throw NSError(domain: "read failure", code: 7)
            }
            preconditionFailure("Read errors must propagate")
        } catch { precondition((error as NSError).code == 7 && clock == 0) }

        clock = 0
        try FanControlWait.until(deadline: 10, now: { clock }, sleep: { clock += $0 }) { clock >= 8.5 }
        precondition(clock >= 8.5 && clock < 8.7, "A delayed ownership handoff must not hit the old eight-second limit")

        let commands = [FanControlRequest(index: 0, automatic: false, targetRPM: 3300),
                        FanControlRequest(index: 1, automatic: false, targetRPM: 3500)]
        let decoded = try JSONDecoder().decode([FanControlRequest].self, from: JSONEncoder().encode(commands))
        precondition(decoded.map(\.index) == [0, 1] && decoded.map(\.targetRPM) == [3300, 3500])
        testRecovery()
        testRequestGate()
        print("8 fan control tests passed")
    }

    static func testRecovery() {
        var clock = 0.0
        var events: [String] = []
        let failure = NSError(domain: "injected", code: 1)
        let outcome = FanAutomaticRecovery.run(count: 3, deadline: 35, now: { clock }, reset: { index, deadline in
            events.append("reset\(index)")
            precondition(deadline == Double(index + 1) * 10, "Each remaining fan gets a fair share")
            clock = deadline
            throw failure
        }, release: { deadline in
            events.append("release")
            precondition(deadline == 35 && clock == 30, "Release retains five seconds")
            clock = deadline
            throw failure
        }, verifyOwnership: {
            events.append("ownership")
            throw failure
        }, verifyFan: { index in
            events.append("verify\(index)")
            if index == 1 { throw failure }
        })
        precondition(clock == 35 && outcome.attemptFailures.count == 4 && outcome.verificationFailures.count == 2)
        precondition(events == ["reset0", "reset1", "reset2", "release", "ownership", "verify0", "verify1", "verify2"])
        let recovered = FanAutomaticRecovery.run(count: 1, deadline: 35, now: { 0 }, reset: { _, _ in
            throw failure
        }, release: { _ in }, verifyOwnership: {}, verifyFan: { _ in })
        precondition(recovered.attemptFailures.count == 1 && recovered.verificationFailures.isEmpty,
                     "Final verified state distinguishes recovered attempt failures")
        precondition(FanAutomaticRecovery.isAutomatic(ownership: 0, modes: [3, 3]),
                     "Documented M4 firmware-owned modes must pass after yielding Ftst")
        precondition(FanAutomaticRecovery.isAutomatic(ownership: 0, modes: [0, 3]))
        precondition(FanAutomaticRecovery.isAutomatic(ownership: 0, modes: [0]))
        for modes: [Double] in [[1], [3, 1], [2], [], [.nan]] {
            precondition(!FanAutomaticRecovery.isAutomatic(ownership: 0, modes: modes),
                         "Manual, unknown, or missing mode readbacks must fail")
        }
        precondition(!FanAutomaticRecovery.isAutomatic(ownership: 1, modes: [3]))
        precondition(!FanAutomaticRecovery.isAutomatic(ownership: .nan, modes: [3]))
    }

    static func testRequestGate() {
        let gate = FanRequestGate()
        precondition(gate.tryAcquire())
        DispatchQueue.concurrentPerform(iterations: 32) { _ in
            precondition(!gate.tryAcquire(), "Busy requests must be rejected")
        }
        gate.release()
        precondition(gate.tryAcquire(), "Released gate must be reusable")
        precondition(!gate.tryAcquire())
        gate.release()
    }
}
