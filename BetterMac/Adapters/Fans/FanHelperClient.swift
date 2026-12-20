import BetterMacDomain
import BetterMacApplication
import Foundation

final class FanHelperClient: FanConnection {
    private let helpers: ManageHelpers
    init(helpers: ManageHelpers) { self.helpers = helpers }

    private let installation = HelperKind.fan
    private let connectionLock = NSLock()
    private var connection: NSXPCConnection?

    var state: HelperState { installation.state }
    var updateAvailable: Bool { installation.updateAvailable }

    func install() async throws {
        defer { resetConnection() }
        try await helpers.execute([installation], action: .setup)
        if state == .requiresApproval { throw ServiceError("시스템 설정에서 BetterMac을 승인하세요.") }
    }

    func uninstall() async throws {
        defer { resetConnection() }
        try await helpers.execute([installation], action: .remove)
    }

    func snapshot(completion: @escaping (Result<ThermalSnapshot, Error>) -> Void) {
        let reply = HelperReply<ThermalSnapshot>(completion: completion)
        withProxy { proxy in
            proxy.snapshot { data, message in
                guard let data else {
                    reply.finish(.failure(NSError(domain: "BetterMacFanHelper", code: 1, userInfo: [NSLocalizedDescriptionKey: message ?? "센서 데이터를 읽지 못했습니다."])))
                    return
                }
                do { reply.finish(.success(try JSONDecoder().decode(ThermalSnapshot.self, from: data))) }
                catch { reply.finish(.failure(error)) }
            }
        } onError: { reply.finish(.failure($0)) }
    }

    func submit(_ commands: [FanCommand], completion: @escaping (Bool, String) -> Void) {
        let requests = commands.map { FanControlRequest(index: $0.index, automatic: $0.automatic, targetRPM: $0.targetRPM) }
        let reply = controlReply(completion)
        guard let data = try? JSONEncoder().encode(requests) else {
            reply.finish(.success((false, "팬 설정 인코딩 실패"))); return
        }
        withProxy { $0.applyFanControls(data) { reply.finish(.success(($0, $1))) } }
        onError: { reply.finish(.failure($0)) }
    }

    func restore(completion: @escaping (Bool, String) -> Void) {
        let reply = controlReply(completion)
        withProxy { $0.restoreAutomatic { reply.finish(.success(($0, $1))) } }
        onError: { reply.finish(.failure($0)) }
    }

    private func controlReply(_ completion: @escaping (Bool, String) -> Void) -> HelperReply<(Bool, String)> {
        // A failed 30-second handoff may need a second bounded handoff to
        // restore automatic ownership. Do not unlock the UI during rollback.
        HelperReply(timeout: 70) { result in
            switch result {
            case .success(let value): completion(value.0, value.1)
            case .failure(let error): completion(false, error.localizedDescription)
            }
        }
    }

    private func withProxy(_ action: (FanHelperProtocol) -> Void, onError: @escaping (Error) -> Void) {
        let connection = helperConnection()
        guard let proxy = connection.remoteObjectProxyWithErrorHandler(onError) as? FanHelperProtocol else {
            onError(NSError(domain: "BetterMacHelper", code: 1, userInfo: [NSLocalizedDescriptionKey: "Fan Helper 연결 실패"]))
            return
        }
        action(proxy)
    }

    private func helperConnection() -> NSXPCConnection {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        if let connection { return connection }
        let newConnection = NSXPCConnection(machServiceName: installation.connectionLabel, options: .privileged)
        newConnection.remoteObjectInterface = NSXPCInterface(with: FanHelperProtocol.self)
        let clear: () -> Void = { [weak self, weak newConnection] in
            guard let self else { return }
            self.connectionLock.lock()
            if self.connection === newConnection { self.connection = nil }
            self.connectionLock.unlock()
        }
        newConnection.invalidationHandler = clear
        newConnection.interruptionHandler = clear
        newConnection.resume()
        connection = newConnection
        return newConnection
    }

    func resetConnection() {
        connectionLock.lock()
        let old = connection
        connection = nil
        connectionLock.unlock()
        old?.invalidate()
    }
}
