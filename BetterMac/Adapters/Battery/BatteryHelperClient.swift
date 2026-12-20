import BetterMacDomain
import BetterMacApplication
import Foundation

final class BatteryHelperClient: BatteryConnection {
    private let helpers: ManageHelpers
    init(helpers: ManageHelpers) { self.helpers = helpers }

    private let installation = HelperKind.battery
    private let connectionLock = NSLock()
    private var connection: NSXPCConnection?

    var state: HelperState { installation.state }
    var updateAvailable: Bool { installation.updateAvailable }
    var revision: Int { installation.installedRevision ?? 0 }

    func install() async throws {
        defer { resetConnection() }
        try await helpers.execute([installation], action: .setup)
        if state == .requiresApproval { throw ServiceError("시스템 설정에서 BetterMac을 승인하세요.") }
    }

    func uninstall() async throws {
        defer { resetConnection() }
        try await helpers.execute([installation], action: .remove)
    }

    var supportsNativeLimit: Bool {
        MacHardware.current.hasInternalBattery && HelperTrust.team != nil
            && ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            && BMCPowerUIChargeClient.isSupported()
    }

    func snapshot() -> BatterySnapshot { MacBattery.battery() }

    func currentNativeLimit() -> (value: Int, error: Error?) {
        var error: NSError?
        let value = BMCPowerUIChargeClient.currentLimitWithError(&error)
        return (value, error)
    }

    func gaugingLimit() async -> Int { BMCPowerUIChargeClient.gaugingLimit() }

    func setNativeLimit(_ limit: Int) -> String? {
        guard !BMCPowerUIChargeClient.applyLimit(limit) else { return nil }
        return BMCPowerUIChargeClient.lastErrorMessage() ?? "충전 제한 적용 실패"
    }

    func submit(_ policy: ChargePolicy, completion: @escaping (Bool, String) -> Void) {
        let reply = HelperReply<(Bool, String)> { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
        withProxy { proxy in
            proxy.updatePolicy(
                enabled: policy.enabled,
                upperLimit: policy.upper,
                lowerLimit: policy.lower,
                temperatureLimit: policy.temperature,
                autoDischarge: policy.autoDischarge,
                calibrationMode: policy.calibrationMode,
                clamshellDischarge: policy.clamshellDischarge,
                sailingMode: policy.sailingMode,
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
        let newConnection = NSXPCConnection(machServiceName: installation.connectionLabel, options: .privileged)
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

    func resetConnection() {
        connectionLock.lock()
        let oldConnection = connection
        connection = nil
        connectionLock.unlock()
        oldConnection?.invalidationHandler = nil
        oldConnection?.interruptionHandler = nil
        oldConnection?.invalidate()
    }
}
