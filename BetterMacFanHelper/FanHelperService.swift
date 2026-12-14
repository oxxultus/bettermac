import Foundation

final class FanHelperService: NSObject, FanHelperProtocol, NSXPCListenerDelegate {
    private let controlQueue = DispatchQueue(label: "com.bettermac.fan-control")
    // Accessed only on controlQueue, including the termination path.
    private var manualFans: Set<Int> = []
    private var stopping = false
    private let controlGate = FanRequestGate()
    private let snapshotGate = FanRequestGate()
    private let sessionID = UUID().uuidString
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: FanHelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func snapshot(reply: @escaping (Data?, String?) -> Void) {
        guard snapshotGate.tryAcquire() else { reply(nil, "팬 상태를 갱신 중입니다."); return }
        DispatchQueue.global(qos: .utility).async {
            let result = Result {
                let snapshot = try FanSMCController.snapshot()
                return try JSONEncoder().encode(ThermalSnapshot(sensors: snapshot.sensors, fans: snapshot.fans,
                    fanDiagnostic: snapshot.fanDiagnostic, helperSessionID: self.sessionID))
            }
            self.snapshotGate.release()
            switch result {
            case .success(let data): reply(data, nil)
            case .failure(let error): reply(nil, error.localizedDescription)
            }
        }
    }

    func applyFanControls(_ data: Data, reply: @escaping (Bool, String) -> Void) {
        guard data.count <= 4096 else { reply(false, "팬 설정 요청이 너무 큽니다."); return }
        submitControl(reply: reply) {
            let requests = try JSONDecoder().decode([FanControlRequest].self, from: data)
            try self.apply(requests)
            return "팬 설정을 적용하고 확인했습니다."
        }
    }

    func setFanControl(index: Int, automatic: Bool, targetRPM: Int, reply: @escaping (Bool, String) -> Void) {
        submitControl(reply: reply) {
            try self.apply([FanControlRequest(index: index, automatic: automatic, targetRPM: targetRPM)])
            return automatic ? "자동 제어로 복귀했습니다." : "팬 속도를 적용했습니다."
        }
    }

    func restoreAutomatic(reply: @escaping (Bool, String) -> Void) {
        submitControl(reply: reply) {
            try FanSMCController.restoreAutomatic()
            self.manualFans.removeAll()
            return "모든 팬을 자동 제어로 복귀했습니다."
        }
    }

    private func apply(_ requests: [FanControlRequest]) throws {
        try FanSMCController.apply(requests)
        for request in requests {
            if request.automatic { manualFans.remove(request.index) }
            else { manualFans.insert(request.index) }
        }
    }

    func prepareToStop() throws {
        try controlQueue.sync {
            stopping = true
            if !manualFans.isEmpty { try FanSMCController.restoreAutomatic() }
        }
    }

    private func submitControl(reply: @escaping (Bool, String) -> Void, operation: @escaping () throws -> String) {
        guard controlGate.tryAcquire() else { reply(false, "팬 제어 처리 중입니다. 완료 후 다시 시도하세요."); return }
        controlQueue.async {
            guard !self.stopping else {
                self.controlGate.release()
                reply(false, "팬 헬퍼 종료 중입니다.")
                return
            }
            let result = Result { try operation() }
            self.controlGate.release()
            switch result {
            case .success(let message): reply(true, message)
            case .failure(let error): reply(false, error.localizedDescription)
            }
        }
    }
}
