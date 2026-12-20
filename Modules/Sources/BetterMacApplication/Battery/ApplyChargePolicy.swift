import BetterMacDomain

public struct ApplyChargePolicy {
    public enum Outcome: Equatable {
        case submitted(String), nativeFailure(String), helperFailure(String)
    }

    private let port: any ChargeControlPort
    public init(port: any ChargeControlPort) { self.port = port }

    public func execute(_ policy: ChargePolicy, completion: @escaping (Outcome) -> Void) {
        let error = policy.nativeLimit.flatMap(port.setNativeLimit)
        // The helper still needs the new discharge and temperature policy if PowerUI fails.
        port.submit(policy) { accepted, message in
            if let error { completion(.nativeFailure(error)) }
            else { completion(accepted ? .submitted(message) : .helperFailure(message)) }
        }
    }
}
