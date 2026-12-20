#if canImport(BetterMacDomain)
import BetterMacDomain
#endif
import Foundation
import Security
import SwiftUI

extension BatteryPowerState {
    var color: Color {
        switch self {
        case .charging: .green
        case .adapter: .orange
        case .automatic: .purple
        case .battery: .blue
        case .unknown: .secondary
        }
    }
}


struct WidgetState: Codable, Equatable {
    enum Kind: String, CaseIterable {
        case battery, turbine, caffeine, overview
        var id: String { "BetterMac." + rawValue }
        var url: URL { URL(string: "bettermac://widget/" + rawValue)! }

        init?(url: URL) {
            guard url.scheme == "bettermac", url.host == "widget", url.pathComponents.count == 2,
                  let kind = Kind(rawValue: url.lastPathComponent) else { return nil }
            self = kind
        }
    }

    struct Battery: Codable, Equatable {
        let level: Int
        let status: BatteryPowerState
        let limit: Int?
        let temperature: Int?
    }

    struct Fans: Codable, Equatable {
        let speeds: [Int]
        let status: String
        var peak: Int? { speeds.max() }
    }

    enum Timer: Codable, Equatable {
        case disabled, idle, running(until: Date?)

        func at(_ now: Date) -> Self {
            if case .running(let end?) = self, end <= now { return .idle }
            return self
        }
    }

    let timer: Timer
    let battery: Battery?
    let batteryNote: String
    let fans: Fans
    var updated: Date

    func shouldReload(after previous: Self?, lastReload: Date) -> Bool {
        guard let previous else { return true }
        return timer != previous.timer || battery?.status != previous.battery?.status ||
            battery?.limit != previous.battery?.limit || batteryNote != previous.batteryNote ||
            fans.status != previous.fans.status || updated.timeIntervalSince(lastReload) >= 900
    }

    // Both targets use the same team-prefixed macOS group. An ad hoc build
    // without a team must never fall back to an unrelated preferences suite.
    private static let location: URL? = {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String],
              let group = groups.first(where: { $0.range(of: #"^[A-Z0-9]{10}\.com\.bettermac\.controls$"#, options: .regularExpression) != nil })
        else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("controls-v1.json")
    }()

    static func read() -> Self? {
        guard let location, let data = try? Data(contentsOf: location) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func save(_ state: Self?) throws {
        guard let location else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(state).write(to: location, options: .atomic)
    }
}
