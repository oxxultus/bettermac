import BetterMacDomain

public protocol HelperRegistry {
    func verify(_ helper: HelperKind) throws
    func isLegacy(_ helper: HelperKind) -> Bool
    func maintainLegacy(_ helpers: [HelperKind], install: Bool) throws
    func unregister(_ helper: HelperKind) async throws
    func register(_ helper: HelperKind) throws
    func state(of helper: HelperKind) -> HelperState
    func needsUpdate(_ helper: HelperKind) -> Bool
}
