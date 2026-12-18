import Foundation

// A disconnected or silent helper must complete each request exactly once.
final class HelperReply<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((Result<Value, Error>) -> Void)?

    init(timeout: TimeInterval = 8, completion: @escaping (Result<Value, Error>) -> Void) {
        self.completion = completion
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [self] in
            finish(.failure(NSError(domain: "BetterMacHelper", code: 408,
                userInfo: [NSLocalizedDescriptionKey: "Helper 응답 시간이 초과되었습니다. 연결 상태를 확인한 뒤 다시 시도해 주세요."])))
        }
    }

    func finish(_ result: Result<Value, Error>) {
        lock.lock()
        let callback = completion
        completion = nil
        lock.unlock()
        callback?(result)
    }
}

enum BatteryHelperState: Equatable {
    case notInstalled
    case requiresApproval
    case enabled
    case unavailable(String)

    var label: String {
        switch self {
        case .notInstalled: "설치 필요"
        case .requiresApproval: "시스템 설정 승인 필요"
        case .enabled: "설치됨"
        case .unavailable(let reason): reason
        }
    }
}

final class BatteryHelperClient {
    static let shared = BatteryHelperClient()
    private let installation = HelperInstallation.battery
    private let connectionLock = NSLock()
    private var connection: NSXPCConnection?

    var state: BatteryHelperState { installation.state }
    var revision: Int { installation.installedRevision ?? 0 }

    func install() throws {
        defer { resetConnection() }
        try installation.maintain(install: true)
    }

    func uninstall() throws {
        defer { resetConnection() }
        try installation.maintain(install: false)
    }

    func updatePolicy(enabled: Bool, upper: Int, lower: Int, temperature: Double, autoDischarge: Bool, calibrationMode: Bool, clamshellDischarge: Bool = false, sailingMode: Bool = false, completion: @escaping (Bool, String) -> Void) {
        let reply = HelperReply<(Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
        withProxy { proxy in
            proxy.updatePolicy(
                enabled: enabled,
                upperLimit: upper,
                lowerLimit: lower,
                temperatureLimit: temperature,
                autoDischarge: autoDischarge,
                calibrationMode: calibrationMode,
                clamshellDischarge: clamshellDischarge,
                sailingMode: sailingMode,
                reply: { reply.finish(.success(($0, $1))) }
            )
        } onError: { reply.finish(.failure($0)) }
    }

    func renewLidTimer(seconds: Double, completion: @escaping (Bool, String) -> Void) {
        let reply = HelperReply<(Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
        withProxy {
            $0.renewLidTimer(seconds: seconds) { reply.finish(.success(($0, $1))) }
        } onError: { reply.finish(.failure($0)) }
    }

    func renewDischarge(active: Bool, externalDisplay: Bool, completion: @escaping (Bool, String) -> Void) {
        let reply = HelperReply<(Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
        withProxy {
            $0.renewDischarge(active: active, externalDisplay: externalDisplay) { reply.finish(.success(($0, $1))) }
        } onError: { reply.finish(.failure($0)) }
    }

    func currentPolicy(completion: @escaping (Bool, Int, Int, Double, Bool, Bool) -> Void, onError: @escaping (Error) -> Void) {
        withProxy { $0.currentPolicy(reply: completion) } onError: { error in onError(error) }
    }

    func probe(completion: @escaping (_ connected: Bool, _ controlAvailable: Bool, _ message: String) -> Void) {
        let reply = HelperReply<(Bool, Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1, value.2)
            case .failure(let error): completion(false, false, error.localizedDescription)
            }
        }
        withProxy { proxy in
            proxy.status { message, _, errorCode in
                reply.finish(.success((true, errorCode == 0, message)))
            }
        } onError: { reply.finish(.failure($0)) }
    }

    func restore(completion: @escaping (Bool, String) -> Void) {
        let reply = HelperReply<(Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
        withProxy { $0.restoreCharging { reply.finish(.success(($0, $1))) } }
        onError: { reply.finish(.failure($0)) }
    }

    private func withProxy(_ action: (BatteryHelperProtocol) -> Void, onError: @escaping (Error) -> Void) {
        let connection = helperConnection()
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ [weak self] error in
            self?.resetConnection()
            onError(error)
        }) as? BatteryHelperProtocol else {
            resetConnection()
            onError(NSError(domain: "BetterMacHelper", code: 1, userInfo: [NSLocalizedDescriptionKey: "Battery Helper 연결 실패"] ))
            return
        }
        action(proxy)
    }

    private func helperConnection() -> NSXPCConnection {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        if let connection { return connection }
        let newConnection = NSXPCConnection(machServiceName: batteryHelperMachService, options: .privileged)
        newConnection.remoteObjectInterface = NSXPCInterface(with: BatteryHelperProtocol.self)
        newConnection.invalidationHandler = { [weak self, weak newConnection] in
            guard let self else { return }
            self.connectionLock.lock()
            if self.connection === newConnection { self.connection = nil }
            self.connectionLock.unlock()
        }
        newConnection.interruptionHandler = { [weak self] in self?.resetConnection() }
        newConnection.resume()
        connection = newConnection
        return newConnection
    }

    private func resetConnection() {
        connectionLock.lock()
        let oldConnection = connection
        connection = nil
        connectionLock.unlock()
        oldConnection?.invalidationHandler = nil
        oldConnection?.interruptionHandler = nil
        oldConnection?.invalidate()
    }
}
