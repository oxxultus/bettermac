import Foundation

enum MenuBarItem: String, CaseIterable, Identifiable {
    case zolpidem, chargeLimit, brightness, turbine, networkSpeed, conversion

    var id: String { rawValue }
    var title: String {
        switch self {
        case .zolpidem: "졸피뎀"
        case .chargeLimit: "충전 제한"
        case .brightness: "밝기"
        case .turbine: "터빈"
        case .networkSpeed: "네트워크 속도"
        case .conversion: "파일 변환"
        }
    }
    var symbol: String {
        switch self {
        case .zolpidem: "pills.fill"
        case .chargeLimit: "bolt.badge.checkmark"
        case .brightness: "sun.max"
        case .turbine: "fan.fill"
        case .networkSpeed: "network"
        case .conversion: "doc.badge.arrow.up"
        }
    }

    var feature: Feature {
        switch self {
        case .zolpidem: .caffeine
        case .chargeLimit: .battery
        case .brightness: .display
        case .turbine: .turbine
        case .networkSpeed: .network
        case .conversion: .conversion
        }
    }

    func width(in widths: [String: Int]) -> Int {
        let standard = [Self.chargeLimit, .turbine, .networkSpeed].contains(self) ? 2 : 1
        return min(2, max(1, widths[rawValue] ?? standard))
    }

    static func loadWidths(from defaults: UserDefaults) -> [String: Int] {
        var widths = defaults.dictionary(forKey: "MenuBarCardWidths") as? [String: Int] ?? [:]
        if widths.removeValue(forKey: "volume") != nil { defaults.set(widths, forKey: "MenuBarCardWidths") }
        return widths
    }

    static func load(from defaults: UserDefaults) -> [Self] {
        let saved = defaults.stringArray(forKey: "MenuBarItems")
        var items: [Self] = []
        for name in saved ?? allCases.filter({ $0 != .conversion }).map(\.rawValue) {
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
        let widths = spans.map { UInt8(min(2, max(1, $0))) }
        var offsets = [UInt32](repeating: 0, count: widths.count)
        let result = bmc_pack(widths, &offsets, widths.count)
        let count = Int(result.columns)
        columns = count
        rows = Int(result.rows)
        cells = zip(widths, offsets).map { span, index in
            Cell(row: Int(index) / count, column: Int(index) % count, span: Int(span))
        }
    }
}
