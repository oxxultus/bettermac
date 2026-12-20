import BetterMacDomain
import Foundation

public struct ManageHelpers {
    private let registry: any HelperRegistry
    public init(registry: any HelperRegistry) { self.registry = registry }

    public struct Failure: LocalizedError {
        public let errorDescription: String?
    }

    // Request approval before restoring hardware or stopping legacy processes.
    public func prepare(_ targets: [HelperKind]) async throws -> Bool {
        for helper in targets { try registry.verify(helper) }
        let legacy = targets.filter(registry.isLegacy)
        for helper in legacy where registry.bundledState(of: helper) == .notInstalled {
            try registry.register(helper)
        }
        for helper in legacy {
            switch registry.bundledState(of: helper) {
            case .enabled: continue
            case .requiresApproval: return false
            default: throw Failure(errorDescription: helper.title + " 내장 헬퍼 등록을 확인하지 못했습니다.")
            }
        }
        return true
    }

    public func execute(_ targets: [HelperKind], action: HelperAction) async throws {
        if action == .setup {
            guard try await prepare(targets) else { throw Failure(errorDescription: "시스템 설정에서 BetterMac을 승인하세요.") }
        } else {
            for helper in targets { try registry.verify(helper) }
        }
        let legacy = [HelperKind.fan, .battery].filter { targets.contains($0) && registry.isLegacy($0) }
        // Unregister any standby jobs first on removal, otherwise they could take control.
        if action == .remove {
            for helper in targets {
                switch registry.bundledState(of: helper) {
                case .enabled, .requiresApproval: try await registry.unregister(helper)
                case .notInstalled: break
                case .unavailable(let reason): throw Failure(errorDescription: reason)
                }
            }
        }
        if !legacy.isEmpty { try registry.removeLegacy(legacy, handingOff: action == .setup) }

        var errors: [String] = []
        if action == .setup {
            for helper in targets where !legacy.contains(helper) {
                do {
                    switch registry.bundledState(of: helper) {
                    case .requiresApproval: continue
                    case .enabled: try await registry.unregister(helper)
                    case .notInstalled: break
                    case .unavailable(let reason): throw Failure(errorDescription: reason)
                    }
                    try registry.register(helper)
                } catch {
                    errors.append(helper.title + " · " + error.localizedDescription)
                }
            }
        }
        for helper in targets {
            let state = registry.bundledState(of: helper)
            let ok = action == .remove ? state == .notInstalled
                : (state == .enabled && !registry.needsUpdate(helper)) || state == .requiresApproval
            if !ok || registry.isLegacy(helper) { errors.append(helper.title + " 헬퍼 상태를 확인하세요.") }
        }
        if !errors.isEmpty { throw Failure(errorDescription: errors.joined(separator: "\n")) }
    }
}
