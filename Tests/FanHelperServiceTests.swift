import Foundation

// Compile the actual RPC service with a hardware-free controller substitute.
enum FanSMCController {
    static var applyOperation: () throws -> Void = {}
    static var snapshotOperation: () throws -> Void = {}
    static func apply(_ requests: [FanControlRequest]) throws { try applyOperation() }
    static func restoreAutomatic() throws {}
    static func snapshot() throws -> ThermalSnapshot {
        try snapshotOperation()
        return ThermalSnapshot(sensors: [], fans: [])
    }
}

@main struct FanHelperServiceTests {
    static func wait(_ semaphore: DispatchSemaphore) {
        precondition(semaphore.wait(timeout: .now() + 3) == .success, "Service reply timed out")
    }

    static func main() throws {
        let service = FanHelperService()
        let done = DispatchSemaphore(value: 0)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let request = try JSONEncoder().encode([FanControlRequest(index: 0, automatic: false, targetRPM: 3300)])
        var padded = request
        padded.append(Data(repeating: 32, count: 4096 - request.count))
        service.applyFanControls(Data(repeating: 32, count: 4097)) { success, _ in
            precondition(!success); done.signal()
        }
        wait(done)
        FanSMCController.applyOperation = { entered.signal(); wait(release) }
        service.applyFanControls(padded) { success, _ in
            precondition(success)
            // Gate must already be released, even when the reply reenters.
            service.restoreAutomatic { restored, _ in precondition(restored); done.signal() }
        }
        wait(entered)
        service.setFanControl(index: 1, automatic: true, targetRPM: 0) { success, _ in
            precondition(!success); done.signal()
        }
        wait(done)
        service.restoreAutomatic { success, _ in precondition(!success); done.signal() }
        wait(done)
        release.signal()
        wait(done)
        FanSMCController.applyOperation = {}
        service.applyFanControls(Data("{".utf8)) { success, _ in precondition(!success); done.signal() }
        wait(done)
        service.applyFanControls(request) { success, _ in precondition(success); done.signal() }
        wait(done)

        FanSMCController.snapshotOperation = {
            entered.signal(); wait(release)
            throw NSError(domain: "injected snapshot failure", code: 1)
        }
        service.snapshot { data, error in precondition(data == nil && error != nil); done.signal() }
        wait(entered)
        service.snapshot { data, error in precondition(data == nil && error != nil); done.signal() }
        wait(done)
        release.signal()
        wait(done)
        FanSMCController.snapshotOperation = {}
        service.snapshot { data, error in
            precondition(error == nil)
            let snapshot = try! JSONDecoder().decode(ThermalSnapshot.self, from: data!)
            precondition(snapshot.helperSessionID != nil)
            done.signal()
        }
        wait(done)
        let legacy = try JSONDecoder().decode(ThermalSnapshot.self, from: Data(#"{"sensors":[],"fans":[]}"#.utf8))
        precondition(legacy.helperSessionID == nil)
        print("PASS: service admission, payload boundary, failures, reentrancy and legacy snapshot compatibility")
    }
}
