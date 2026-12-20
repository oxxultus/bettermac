import BetterMacDomain

public struct ControlFans {
    private let port: any FanControlPort
    public init(port: any FanControlPort) { self.port = port }

    public func apply(_ commands: [FanCommand], completion: @escaping (Bool, String) -> Void) {
        guard !commands.isEmpty, Set(commands.map(\.index)).count == commands.count,
              commands.allSatisfy({ $0.index >= 0 && $0.targetRPM >= 0 }) else {
            completion(false, "팬 제어 대상을 확인하세요.")
            return
        }
        port.submit(commands, completion: completion)
    }

    public func restore(completion: @escaping (Bool, String) -> Void) {
        port.restore(completion: completion)
    }
}
