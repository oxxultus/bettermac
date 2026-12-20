import Foundation

enum Feature: String, CaseIterable, Identifiable {
    case overview
    case battery
    case turbine
    case caffeine
    case display
    case network
    case conversion
    case appearance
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
        case .conversion: "파일 변환"
        case .appearance: "모양과 노치"
        case .appSettings: "일반 설정"
        }
    }

    var quickTitle: String {
        switch self {
        case .battery: "배터리"
        case .caffeine: "잠자기 방지"
        case .display: "밝기"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .battery: "battery.75percent"
        case .display: "display"
        case .turbine: "fan"
        case .network: "waveform.path.ecg"
        case .caffeine: "cup.and.saucer"
        case .conversion: "doc.badge.arrow.up"
        case .appearance: "paintpalette"
        case .appSettings: "slider.horizontal.3"
        }
    }

    var canDisable: Bool { self != .overview && self != .appearance && self != .appSettings }

    static let configurable = allCases.filter(\.canDisable)

    static func sidebar(excluding hidden: Set<Feature>) -> [Feature] {
        [.overview] + configurable.filter { !hidden.contains($0) }
    }

    func destination(excluding hidden: Set<Feature>) -> Feature {
        canDisable && hidden.contains(self) ? .appSettings : self
    }
}
