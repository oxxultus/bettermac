import Foundation

enum Feature: String, CaseIterable, Identifiable {
    case overview
    case caffeine
    case battery
    case turbine
    case display
    case network
    case appSettings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "개요"
        case .battery: "볼트"
        case .display: "프리즘"
        case .turbine: "터빈"
        case .network: "네트워크"
        case .caffeine: "졸피뎀"
        case .appSettings: "설정"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .battery: "battery.75percent"
        case .display: "display"
        case .turbine: "fan"
        case .network: "network"
        case .caffeine: "pills.fill"
        case .appSettings: "gearshape"
        }
    }

    var canDisable: Bool { self != .overview && self != .appSettings }

    static let configurable = allCases.filter(\.canDisable)

    static func sidebar(excluding hidden: Set<Feature>) -> [Feature] {
        [.overview] + configurable.filter { !hidden.contains($0) }
    }

    func destination(excluding hidden: Set<Feature>) -> Feature {
        canDisable && hidden.contains(self) ? .appSettings : self
    }
}
