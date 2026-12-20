import BetterMacApplication
import BetterMacDomain
import Foundation

protocol HelperConnection: AnyObject {
    var state: HelperState { get }
    var updateAvailable: Bool { get }
    func install() async throws
    func uninstall() async throws
    func resetConnection()
}

protocol BatteryConnection: HelperConnection, ChargeControlPort {
    var revision: Int { get }
    var supportsNativeLimit: Bool { get }
    func snapshot() -> BatterySnapshot
    func currentNativeLimit() -> (value: Int, error: Error?)
    func gaugingLimit() async -> Int
    func renewLidTimer(seconds: Double, completion: @escaping (Bool, String) -> Void)
    func renewDischarge(active: Bool, externalDisplay: Bool, completion: @escaping (Bool, String) -> Void)
    func currentPolicy(completion: @escaping (Bool, Int, Int, Double, Bool, Bool) -> Void, onError: @escaping (Error) -> Void)
    func probe(completion: @escaping (_ connected: Bool, _ controlAvailable: Bool, _ message: String) -> Void)
    func restore(completion: @escaping (Bool, String) -> Void)
}

protocol FanConnection: HelperConnection, FanControlPort {
    func snapshot(completion: @escaping (Result<ThermalSnapshot, Error>) -> Void)
}

protocol HelperEnvironment: HelperRegistry {
    func state(of helper: HelperKind) -> HelperState
    var hasTeam: Bool { get }
    var canManage: Bool { get }
    func canAutoUpdate(_ kind: HelperKind) -> Bool
    func openApprovalSettings()
    func trashVerifiedApplication() throws
}
