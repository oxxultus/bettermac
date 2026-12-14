import Foundation

enum Feature: String, CaseIterable, Identifiable {
    case overview
    case caffeine
    case battery
    case turbine
    case display
    case network
    case audio
    case appSettings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "개요"
        case .battery: "볼트"
        case .display: "프리즘"
        case .turbine: "터빈"
        case .audio: "오디오"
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
        case .audio: "speaker.wave.2"
        case .network: "network"
        case .caffeine: "pills.fill"
        case .appSettings: "gearshape"
        }
    }

    var canDisable: Bool { self != .overview && self != .appSettings }
}

enum MenuBarItem: String, CaseIterable, Identifiable {
    case zolpidem, chargeLimit, brightness, turbine, volume, networkSpeed

    var id: String { rawValue }
    var title: String {
        switch self {
        case .zolpidem: "졸피뎀"
        case .chargeLimit: "충전 제한"
        case .brightness: "밝기"
        case .turbine: "터빈"
        case .volume: "음량"
        case .networkSpeed: "네트워크 속도"
        }
    }
    var symbol: String {
        switch self {
        case .zolpidem: "pills.fill"
        case .chargeLimit: "bolt.badge.checkmark"
        case .brightness: "sun.max"
        case .turbine: "fan.fill"
        case .volume: "speaker.wave.2"
        case .networkSpeed: "network"
        }
    }

    var feature: Feature {
        switch self {
        case .zolpidem: .caffeine
        case .chargeLimit: .battery
        case .brightness: .display
        case .turbine: .turbine
        case .volume: .audio
        case .networkSpeed: .network
        }
    }

    func width(in widths: [String: Int]) -> Int {
        let standard = [Self.chargeLimit, .turbine, .networkSpeed].contains(self) ? 2 : 1
        return min(2, max(1, widths[rawValue] ?? standard))
    }

    static func load(from defaults: UserDefaults) -> [Self] {
        let saved = defaults.stringArray(forKey: "MenuBarItems")
        var items: [Self] = []
        for name in saved ?? allCases.map(\.rawValue) {
            if let item = Self(rawValue: name), !items.contains(item) { items.append(item) }
        }
        // Mark fresh installs too, so the first manual removal survives relaunch.
        for (item, key) in [(Self.networkSpeed, "MenuBarNetworkSpeedAddedV1"), (.turbine, "MenuBarTurbineAddedV1")] {
            guard !defaults.bool(forKey: key) else { continue }
            if !items.contains(item) { items.append(item) }
            defaults.set(true, forKey: key)
        }
        if items.isEmpty { items = [.zolpidem] }
        if let saved, saved != items.map(\.rawValue) { defaults.set(items.map(\.rawValue), forKey: "MenuBarItems") }
        return items
    }
}

extension Array where Element == MenuBarItem {
    func visible(disabled: Set<Feature>, showChargeLimit: Bool) -> Self {
        filter { !disabled.contains($0.feature) && ($0 != .chargeLimit || showChargeLimit) }
    }

    mutating func move(_ item: MenuBarItem, by offset: Int, among visible: Self) {
        guard let index = visible.firstIndex(of: item), visible.indices.contains(index + offset),
              let from = firstIndex(of: item), let to = firstIndex(of: visible[index + offset]) else { return }
        swapAt(from, to)
    }
}

struct SummaryGrid {
    struct Cell: Equatable {
        let row: Int
        let column: Int
        let span: Int
    }
    let columns: Int
    let cells: [Cell]
    let rows: Int

    init(spans: [Int]) {
        let spans = spans.map { min(2, max(1, $0)) }
        let columns = min(spans.contains(1) ? 3 : 2, max(1, spans.reduce(0, +)))
        var occupied: [[Bool]] = []
        self.columns = columns
        cells = spans.map { span in
            for row in occupied.indices {
                for column in 0...(columns - span) where occupied[row][column..<(column + span)].allSatisfy({ !$0 }) {
                    for c in column..<(column + span) { occupied[row][c] = true }
                    return Cell(row: row, column: column, span: span)
                }
            }
            occupied.append((0..<columns).map { $0 < span })
            return Cell(row: occupied.count - 1, column: 0, span: span)
        }
        rows = occupied.count
    }
}
