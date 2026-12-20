public enum HelperKind: CaseIterable, Sendable {
    case battery, fan

    public var title: String { self == .battery ? "배터리" : "팬" }

    public func canAutoUpdate(installed: Int?, offered: Int?, legacy: Bool) -> Bool {
        guard let installed, let offered, installed < offered else { return false }
        // Older fan daemons require a manual HID safety check and may need a restart.
        return self != .fan || !legacy || installed >= 13
    }
}

public enum HelperState: Equatable {
    case notInstalled
    case requiresApproval
    case enabled
    case unavailable(String)

    public var label: String {
        switch self {
        case .notInstalled: "설치 필요"
        case .requiresApproval: "시스템 설정 승인 필요"
        case .enabled: "설치됨"
        case .unavailable(let reason): reason
        }
    }
}

public enum HelperAction: Equatable {
    case setup, migrate, remove
}

// Planning is side-effect free. A deliberate removal or denied approval survives app updates.
public struct HelperPlan {
    let supported: Bool
    let requested: Bool
    let installed: Bool
    let pendingApproval: Bool
    let legacy: Bool
    let outdated: Bool

    public init(supported: Bool, requested: Bool, installed: Bool, pendingApproval: Bool, legacy: Bool, outdated: Bool) {
        self.supported = supported
        self.requested = requested
        self.installed = installed
        self.pendingApproval = pendingApproval
        self.legacy = legacy
        self.outdated = outdated
    }

    public func includes(_ action: HelperAction, firstLaunch: Bool = false, automatic: Bool = false) -> Bool {
        switch action {
        case .remove: return installed || pendingApproval || legacy
        case .migrate: return supported && legacy
        case .setup:
            guard supported, !pendingApproval else { return false }
            if installed { return outdated }
            return !automatic || (requested && firstLaunch)
        }
    }
}
