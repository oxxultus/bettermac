import BetterMacDomain
import Foundation

public struct ManageHelpers {
    private let registry: any HelperRegistry
    public init(registry: any HelperRegistry) { self.registry = registry }

    public struct Failure: LocalizedError {
        public let errorDescription: String?
    }

    public func execute(_ targets: [HelperKind], action: HelperAction) async throws {
        // Preflight every signature before making the first privileged change.
        for helper in targets { try registry.verify(helper) }
        let legacy = [HelperKind.fan, .battery].filter { targets.contains($0) && registry.isLegacy($0) }
        if !legacy.isEmpty { try registry.maintainLegacy(legacy, install: action == .setup) }
        let embedded = targets.filter { !legacy.contains($0) }
        var errors: [String] = []
        for helper in (action == .migrate ? legacy : embedded) {
            do {
                let current = registry.state(of: helper)
                if action != .migrate && (current == .enabled || current == .requiresApproval) {
                    try await registry.unregister(helper)
                }
                if action != .remove { try registry.register(helper) }
            } catch {
                errors.append(helper.title + " · " + error.localizedDescription)
            }
        }
        for helper in targets {
            let state = registry.state(of: helper)
            let ok = action == .remove ? state == .notInstalled
                : (state == .enabled && !registry.needsUpdate(helper)) || state == .requiresApproval
            if !ok { errors.append(helper.title + " 헬퍼 상태를 확인하세요.") }
        }
        if !errors.isEmpty { throw Failure(errorDescription: errors.joined(separator: "\n")) }
    }
}
